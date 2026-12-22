# Мини-интерпретатор x86-64 для kaskad.exe: код берётся из самого exe, Win32 — заглушки.
import re,subprocess,struct,sys,random
EXE=sys.argv[1]; OD="x86_64-w64-mingw32-objdump"
raw=open(EXE,"rb").read(); M64=(1<<64)-1
pe=struct.unpack_from("<I",raw,0x3c)[0]; ns=struct.unpack_from("<H",raw,pe+6)[0]; os_=struct.unpack_from("<H",raw,pe+20)[0]
ep=struct.unpack_from("<I",raw,pe+24+16)[0]; BASE=struct.unpack_from("<Q",raw,pe+24+24)[0]
IMG=bytearray(0x10000); STK=bytearray(0x10000); SB=0x7fff0000; prot=[]
for i in range(ns):
    o=pe+24+os_+40*i; vs,va,rs,rp=struct.unpack_from("<4I",raw,o+8); ch=struct.unpack_from("<I",raw,o+36)[0]
    n=min(rs,vs); IMG[va:va+n]=raw[rp:rp+n]; prot.append((BASE+va,BASE+va+max(vs,1),ch))
def loc(a,n,w):
    if BASE<=a and a+n<=BASE+len(IMG):
        for lo,hi,ch in prot:
            if lo<=a and a+n<=((hi+4095)&~4095):
                assert not w or ch&0x80000000,("write to RO",hex(a)); return IMG,a-BASE
    if SB<=a and a+n<=SB+len(STK): 
        assert not w or a>=R["rsp"] ,("below rsp",hex(a)); return STK,a-SB
    raise Exception(f"access violation {a:#x} n={n} w={w}")
def rd(a,n): m,o=loc(a,n,0); return int.from_bytes(m[o:o+n],"little")
def wr(a,n,v): m,o=loc(a,n,1); m[o:o+n]=(v&((1<<8*n)-1)).to_bytes(n,"little")
imp={}
d=struct.unpack_from("<I",raw,pe+24+112+8)[0]
def cs(rva): e=IMG.index(0,rva); return IMG[rva:e].decode()
while True:
    ilt,_,_,nm,iat=struct.unpack_from("<5I",IMG,d)
    if not nm: break
    k=0
    while True:
        t=struct.unpack_from("<Q",IMG,(ilt or iat)+8*k)[0]
        if not t: break
        imp[BASE+iat+8*k]=cs(t+2); k+=1
    d+=20
REG={}
for b in ["ax","bx","cx","dx","si","di","bp","sp"]:
    q="r"+b; REG[q]=(q,8); REG["e"+b]=(q,4); REG[b]=(q,2); REG[(b[0] if b[1]=="x" else b)+"l"]=(q,1)
for i in range(8,16):
    q=f"r{i}"; REG[q]=(q,8); REG[q+"d"]=(q,4); REG[q+"w"]=(q,2); REG[q+"b"]=(q,1)
R={r:random.getrandbits(64) for r,(q,n) in REG.items() if n==8}
SZ={"BYTE":1,"WORD":2,"DWORD":4,"QWORD":8}
def parse(s,nxt):
    s=s.strip()
    if s in REG: return ("r",)+REG[s]
    m=re.match(r"(?:(\w+) PTR )?\[(.+)\]$",s)
    if m:
        t=[];dsp=0
        for g,x in re.findall(r"([+-]?)([^+-]+)",m[2]):
            sg=-1 if g=="-" else 1
            if x=="rip": dsp+=nxt
            elif "*" in x: r,k=x.split("*"); t.append((r,int(k)))
            elif x in REG: t.append((x,1))
            else: dsp+=sg*int(x,16)
        return ("m",SZ.get(m[1]),t,dsp)
    return ("i",int(s,16))
code={}; prev=None
for l in subprocess.run([OD,"-d","-M","intel","--no-show-raw-insn",EXE],capture_output=True,text=True).stdout.split("\n"):
    m=re.match(r"\s*([0-9a-f]+):\s+(.*?)(\s+#.*)?$",l)
    if m:
        a=int(m[1],16)
        if prev: code[prev[0]]=(prev[1],a)
        prev=(a,m[2].strip())
dec={}
def decode(a):
    s,n=code[a]; p=s.split(None,1); op=p[0]; ar=p[1] if len(p)>1 else ""
    if op=="rep": r=("repstos",[],n)
    elif op[0]=="j" or op=="call":
        if "[" in ar: r=(op,[parse(ar,n)],n)
        else: r=(op,[("i",int(ar.split()[0],16))],n)
    else: r=(op,[parse(x,n) for x in ar.split(",")] if ar and op!="nop" else [],n)
    dec[a]=r; return r
def ea(o): return (sum(R[r]*k for r,k in o[2])+o[3])&M64
def size(ops):
    for o in ops:
        if o[0]=="r": return o[2]
        if o[0]=="m" and o[1]: return o[1]
def get(o,n):
    if o[0]=="r": return R[o[1]]&((1<<8*n)-1)
    if o[0]=="m": return rd(ea(o),n)
    return o[1]&((1<<8*n)-1)
def put(o,n,v):
    v&=(1<<8*n)-1
    if o[0]=="m": wr(ea(o),n,v)
    elif n>=4: R[o[1]]=v
    else: R[o[1]]=R[o[1]]&~((1<<8*n)-1)|v
F=dict(z=0,s=0,c=0,o=0)
def sx(v,n): return v-(1<<8*n) if v>>(8*n-1)&1 else v
def zs(v,n): F["z"]=v==0; F["s"]=v>>(8*n-1)&1
CC={"e":lambda:F["z"],"ne":lambda:not F["z"],"l":lambda:F["s"]!=F["o"],"ge":lambda:F["s"]==F["o"],"le":lambda:F["z"] or F["s"]!=F["o"],"g":lambda:not F["z"] and F["s"]==F["o"],"b":lambda:F["c"],"ae":lambda:not F["c"],"a":lambda:not F["c"] and not F["z"],"be":lambda:F["c"] or F["z"],"s":lambda:F["s"],"ns":lambda:not F["s"]}
steps=0; STOP=0xdead0000
def push(v): R["rsp"]-=8; wr(R["rsp"],8,v)
def run(a):
    global steps
    while a!=STOP:
        op,o,n=dec.get(a) or decode(a); steps+=1; a=n
        if op in("mov","movabs"): z=size(o); put(o[0],z,get(o[1],z))
        elif op in("movzx","movsx"): z=o[1][2] if o[1][0]=="r" else o[1][1]; v=get(o[1],z); put(o[0],o[0][2],sx(v,z) if op=="movsx" else v)
        elif op=="lea": put(o[0],o[0][2],ea(o[1]))
        elif op in("add","sub","cmp"):
            z=size(o);x=get(o[0],z);y=get(o[1],z);r=x+y if op=="add" else x-y; m=(1<<8*z)-1
            F["c"]=not 0<=r<=m; F["o"]=(sx(x,z)+sx(y,z) if op=="add" else sx(x,z)-sx(y,z))!=sx(r&m,z); zs(r&m,z)
            if op!="cmp": put(o[0],z,r)
        elif op in("xor","or","and","test"):
            z=size(o);x=get(o[0],z);y=get(o[1],z);r=x^y if op=="xor" else x|y if op=="or" else x&y
            F["c"]=F["o"]=0;zs(r,z)
            if op!="test": put(o[0],z,r)
        elif op in("shl","shr"):
            z=size(o);c=get(o[1],1) if len(o)>1 else 1;x=get(o[0],z);r=(x<<c if op=="shl" else x>>c)&((1<<8*z)-1);put(o[0],z,r);zs(r,z)
        elif op=="imul": z=o[0][2]; x,y=(o[1],o[2]) if len(o)==3 else (o[0],o[1]); put(o[0],z,sx(get(x,z),z)*sx(get(y,z),z))
        elif op=="div": z=size(o);assert z==4;x=(R["rdx"]&0xffffffff)<<32|R["rax"]&0xffffffff;y=get(o[0],4);assert y and x//y<1<<32,"#DE";R["rax"]=x//y;R["rdx"]=x%y
        elif op=="neg": z=size(o);r=-get(o[0],z)&((1<<8*z)-1);put(o[0],z,r);zs(r,z)
        elif op in("inc","dec"):
            z=size(o);x=sx(get(o[0],z),z)+(1 if op=="inc" else -1);r=x&((1<<8*z)-1);F["o"]=sx(r,z)!=x;zs(r,z);put(o[0],z,r)
        elif op=="bt": z=size(o);F["c"]=get(o[0],z)>>(get(o[1],z)%(8*z))&1
        elif op=="cmove": 
            z=o[0][2]; put(o[0],z,get(o[1],z) if F["z"] else get(o[0],z))
        elif op=="push": push(get(o[0],8))
        elif op=="pop": v=rd(R["rsp"],8);R["rsp"]+=8;put(o[0],8,v)
        elif op=="repstos":
            for i in range(R["rcx"]): wr(R["rdi"],8,R["rax"]);R["rdi"]+=8
            R["rcx"]=0
        elif op=="call": push(n); a=o[0][1]
        elif op=="ret": a=rd(R["rsp"],8);R["rsp"]+=8
        elif op=="jmp":
            if o[0][0]=="m": api(imp[ea(o[0])]); a=rd(R["rsp"],8);R["rsp"]+=8
            else: a=o[0][1]
        elif op=="nop": pass
        elif op[0]=="j" and op[1:] in CC:
            if CC[op[1:]](): a=o[0][1]
        else: raise Exception("op "+op)
def call(a,*args):          # вызов оконной процедуры «от Windows»
    vol=dict(R); f=dict(F)
    for r in R:
        if r!="rsp": R[r]=random.getrandbits(64)
    keep={r:R[r] for r in("rbx","rbp","rsi","rdi","r12","r13","r14","r15")}
    for r,v in zip(("rcx","rdx","r8","r9"),args): R[r]=v&M64
    R["rsp"]=((R["rsp"]&~15)-256); push(STOP); sp=R["rsp"]; run(a)
    assert R["rsp"]==sp+8,"стек WndProc"
    for r,v in keep.items(): assert R[r]==v,("не сохранён",r)
    ret=R["rax"]; R.update(vol); F.update(f); return ret
def ws(a,n=None):
    b=b""
    while (n is None and rd(a,2)) or (n is not None and len(b)<2*n): b+=rd(a,2).to_bytes(2,"little"); a+=2
    return b.decode("utf-16le")
class G: pass
g=G(); g.t=1000; g.h={}; g.nh=0x100; g.frame=None; g.inv=False; g.quit=None; g.destroyed=False; g.made={}; g.live=set(); g.log=[]
def H(kind,*v): g.nh+=4; g.h[g.nh]=(kind,)+v; return g.nh
def s32(v): return sx(v&0xffffffff,4)
css=lambda c:"#%02x%02x%02x"%(c&255,c>>8&255,c>>16&255)
def api(name):
    assert R["rsp"]%16==8,("выравнивание стека",name)
    A=[R["rcx"],R["rdx"],R["r8"],R["r9"]]; st=R["rsp"]+0x28; S=lambda i:rd(st+8*i,8); r=1
    if name=="CreateSolidBrush": r=H("brush",css(A[0]))
    elif name=="GetStockObject": r=H("brush",None) if A[0]==5 else H("pen",None) if A[0]==8 else 1/0
    elif name=="CreatePen": assert A[0]==0; r=H("pen",css(A[2]))
    elif name=="CreateFontW": r=H("font",-s32(A[0]),S(0)&0xffffffff,ws(S(9))); assert S(4)==1; g.log.append(g.h[r])
    elif name=="GetTickCount64": r=g.t
    elif name=="GetModuleHandleW": r=BASE
    elif name in("LoadIconW","LoadCursorW"): assert A[0]==0 and A[1]==32512; r=H(name)
    elif name=="RegisterClassExW":
        c=A[0]; assert rd(c,4)==80; g.proc=rd(c+8,8); g.cls=ws(rd(c+64,8)); assert rd(c+56,8)==0 and rd(c+16,8)==0 and rd(c+24,8)==BASE
    elif name=="AdjustWindowRect": 
        wr(A[0],4,-8);wr(A[0]+4,4,-31);wr(A[0]+8,4,rd(A[0]+8,4)+8);wr(A[0]+12,4,rd(A[0]+12,4)+8)
    elif name=="CreateWindowExW":
        assert ws(A[1])==g.cls; g.log.append(("window",ws(A[2]),hex(A[3]),s32(S(0)),s32(S(1)),s32(S(2)),s32(S(3)),S(4),S(5),hex(S(6)),S(7))); r=g.hwnd=H("wnd"); g.inv=True
        call(g.proc,r,0x81,0,0)
    elif name=="SetTimer": assert A[0]==g.hwnd and A[3]==0; g.log.append(("timer",A[2]))
    elif name=="GetMessageW": r=g.pump(A[0])
    elif name=="TranslateMessage": pass
    elif name=="DispatchMessageW": call(g.proc,rd(A[0],8),rd(A[0]+8,4),rd(A[0]+16,8),rd(A[0]+24,8))
    elif name=="DefWindowProcW": r=1
    elif name=="BeginPaint": g.inv=False; wr(A[1],8,1); wr(A[1]+64,8,0); r=H("dc"); g.live.add(r)
    elif name=="CreateCompatibleDC": r=H("dc"); g.live.add(r); g.sel={"brush":None,"pen":None,"font":None,"bmp":1}; g.svg=[]; g.mem=r
    elif name=="CreateCompatibleBitmap": r=H("bmp"); g.live.add(r)
    elif name=="SelectObject":
        if A[1]==1: g.sel["bmp"]=1; r=2
        else: k=g.h[A[1]][0]; assert A[0]==g.mem; r=g.sel[k] or 1; g.sel[k]=A[1]
    elif name in("SetBkMode",): assert A[1]==1
    elif name=="SetTextColor": g.tc=css(A[1])
    elif name=="FillRect":
        l,t,rr,b=[s32(rd(A[1]+4*i,4)) for i in range(4)]; g.svg.append(f'<rect x="{l}" y="{t}" width="{rr-l}" height="{b-t}" fill="{g.h[A[2]][1]}"/>')
    elif name=="RoundRect":
        l,t,rr,b,w,h=s32(A[1]),s32(A[2]),s32(A[3]),*[s32(S(i)) for i in range(3)]
        br=g.h[g.sel["brush"]][1];pn=g.h[g.sel["pen"]][1]
        g.svg.append(f'<rect x="{l}" y="{t}" width="{rr-l-1}" height="{b-t-1}" rx="{w/2}" fill="{br or "none"}" stroke="{pn or "none"}"/>')
    elif name=="TextOutW":
        f=g.h[g.sel["font"]]; s=ws(A[3],S(0)&0xffffffff); y=s32(A[2])
        g.svg.append(f'<text x="{s32(A[1])}" y="{y+f[1]*1.07:.1f}" font-size="{f[1]}" font-weight="{f[2]}" font-family="{"Menlo" if f[3]=="Consolas" else "Helvetica"}" fill="{g.tc}">{s}</text>'); 
    elif name=="BitBlt":
        assert [s32(x) for x in A[1:4]]==[0,0,530] and S(0)==624 and S(1)==g.mem and S(2)==S(3)==0 and S(4)==0xCC0020; g.frame=list(g.svg)
    elif name in("DeleteObject","DeleteDC"): g.live.discard(A[0]); 
    elif name=="EndPaint": g.live={x for x in g.live if g.h[x][0]!="dc" or x==g.mem and False}
    elif name=="InvalidateRect": g.inv=True
    elif name=="DestroyWindow": g.destroyed=True; call(g.proc,A[0],2,0,0)
    elif name=="PostQuitMessage": g.quit=A[0]
    elif name=="ExitProcess": raise SystemExit(A[0])
    else: raise Exception("нет заглушки "+name)
    # как настоящая Windows: портим изменяемые регистры и теневое место
    for q in("rcx","rdx","r8","r9","r10","r11"): R[q]=random.getrandbits(64)
    sp=R["rsp"]
    for i in range(4): wr(sp+8+8*i,8,random.getrandbits(64))
    R["rax"]=r&M64
DATA=BASE+0x2000
def st(o): return s32(rd(DATA+o,4))
def state(): return dict(p=st(0),r=st(4),x=st(8),y=st(12),next=st(16),score=st(20),lines=st(24),level=st(28),over=st(36),pause=st(40))
def board(): return [list(IMG[0x2000+64+10*i:0x2000+74+10*i]) for i in range(20)]
def save(f):
    open(f,"w").write('<svg xmlns="http://www.w3.org/2000/svg" width="530" height="624">'+"".join(g.frame)+"</svg>")
def start(script):
    it=script()
    def pump(m):
        if g.quit is not None: return 0
        if g.inv: msg,w=0xF,0
        else: msg,w=next(it)
        for i in range(6): wr(m+8*i,8,0)
        wr(m,8,g.hwnd);wr(m+8,4,msg);wr(m+16,8,w); return 1
    g.pump=pump; R["rsp"]=SB+0xF008
    try: run(BASE+ep)
    except SystemExit as e: return e.code
