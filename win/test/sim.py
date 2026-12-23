# Мини-интерпретатор x86-64 для kaskad.exe: код берётся из самого exe, Win32 — заглушки.
import re,subprocess,struct,sys,random,os,math
EXE=sys.argv[1]; OD="x86_64-w64-mingw32-objdump"
raw=open(EXE,"rb").read(); M64=(1<<64)-1
pe=struct.unpack_from("<I",raw,0x3c)[0]; ns=struct.unpack_from("<H",raw,pe+6)[0]; os_=struct.unpack_from("<H",raw,pe+20)[0]
ep=struct.unpack_from("<I",raw,pe+24+16)[0]; BASE=struct.unpack_from("<Q",raw,pe+24+24)[0]
IMG=bytearray(0x10000); STK=bytearray(0x10000); SB=0x7fff0000; prot=[]; SEC={}
for i in range(ns):
    o=pe+24+os_+40*i; vs,va,rs,rp=struct.unpack_from("<4I",raw,o+8); ch=struct.unpack_from("<I",raw,o+36)[0]
    SEC[raw[o:o+8].rstrip(b"\0").decode()]=BASE+va; n=min(rs,vs); IMG[va:va+n]=raw[rp:rp+n]; prot.append((BASE+va,BASE+va+max(vs,1),ch))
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
for i in range(8): REG[f"xmm{i}"]=(f"xmm{i}",16)
for b in ["ax","bx","cx","dx","si","di","bp","sp"]:
    q="r"+b; REG[q]=(q,8); REG["e"+b]=(q,4); REG[b]=(q,2); REG[(b[0] if b[1]=="x" else b)+"l"]=(q,1)
for i in range(8,16):
    q=f"r{i}"; REG[q]=(q,8); REG[q+"d"]=(q,4); REG[q+"w"]=(q,2); REG[q+"b"]=(q,1)
R={r:random.getrandbits(64) for r,(q,n) in REG.items() if n>=8}
FL=struct.Struct("<f"); f32=lambda v:FL.unpack(FL.pack(v))[0]      # округление до float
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
def sse(op,d,s):          # команды SSE: сразу готовая функция, их в кадре десятки тысяч; в xmm лежит float
    D,Z=d[1],s[1]; reg=s[0]=="r"
    def load(): m,o=loc(ea(s),4,0); return FL.unpack_from(m,o)[0]
    if op=="movss" and d[0]=="m":
        def f(): m,o=loc(ea(d),4,1); FL.pack_into(m,o,R[Z])
    elif op=="movss":
        assert not reg
        def f(): R[D]=load()
    elif op=="movaps":
        assert reg and d[0]=="r"
        def f(): R[D]=R[Z]
    elif op=="xorps":
        assert d==s
        def f(): R[D]=0.
    elif op=="cvtsi2ss":
        def f(): R[D]=f32(sx(get(s,4),4))
    else:
        assert reg
        if op=="mulss":
            def f(): R[D]=f32(R[D]*R[Z])
        elif op=="addss":
            def f(): R[D]=f32(R[D]+R[Z])
        else:
            def f(): R[D]=f32(R[D]-R[Z])
    return f
def quick(op,o):          # самые частые целочисленные команды — тоже функции; переход возвращает адрес
    if op=="jmp" and o[0][0]=="i":
        t=o[0][1]; return lambda: t
    if op[0]=="j" and op[1:] in CC:
        t=o[0][1]; c=CC[op[1:]]; return lambda: t if c() else None
    if not o or o[0][0]!="r" or o[0][2]<4: return
    D,z=o[0][1:]; m=(1<<8*z)-1; h=8*z-1
    if op in("inc","dec"):
        k=1 if op=="inc" else -1; lim=1<<h if k==1 else m>>1      # переполнение: 7F..→80.. и 80..→7F..
        def f(): v=R[D]+k&m; F["o"]=v==lim; F["z"]=v==0; F["s"]=v>>h; R[D]=v
        return f
    if len(o)!=2 or o[1][0]!="r": return
    Z=o[1][1]
    if op=="mov" and o[1][2]==z:
        def f(): R[D]=R[Z]&m
        return f
    if op=="test" and Z==D:
        def f(): v=R[D]&m; F["c"]=F["o"]=0; F["z"]=v==0; F["s"]=v>>h
        return f
def decode(a):
    s,n=code[a]; p=s.split(None,1); op=p[0]; ar=p[1] if len(p)>1 else ""
    if op=="rep": r=("repstosd" if "DWORD" in ar else "repstos",[],n)
    elif op[0]=="j" or op=="call":
        if "[" in ar or ar in REG: r=(op,[parse(ar,n)],n)
        else: r=(op,[("i",int(ar.split()[0],16))],n)
    else: r=(op,[parse(x,n) for x in ar.split(",")] if ar and op!="nop" else [],n)
    if op in("movss","movaps","xorps","cvtsi2ss","mulss","addss","subss"): r=(sse(op,*r[1]),None,n)
    elif r[1]:
        q=quick(op,r[1])
        if q: r=(q,None,n)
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
CC={"e":lambda:F["z"],"ne":lambda:not F["z"],"l":lambda:F["s"]!=F["o"],"ge":lambda:F["s"]==F["o"],"le":lambda:F["z"] or F["s"]!=F["o"],"g":lambda:not F["z"] and F["s"]==F["o"],"b":lambda:F["c"],"ae":lambda:not F["c"],"a":lambda:not F["c"] and not F["z"],"be":lambda:F["c"] or F["z"],"c":lambda:F["c"],"s":lambda:F["s"],"ns":lambda:not F["s"]}
steps=0; STOP=0xdead0000; DPIFN=0x7ffa1000
def push(v): R["rsp"]-=8; wr(R["rsp"],8,v)
def run(a):
    global steps
    while a!=STOP:
        op,o,n=dec.get(a) or decode(a); steps+=1; a=n
        if o is None:
            t=op()
            if t is not None: a=t
        elif op in("mov","movabs"): z=size(o); put(o[0],z,get(o[1],z))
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
        elif op=="repstosd":      # заливка картинки: рамка должна быть ровно в размер окна
            assert R["rdi"]==0x5550000 and R["rcx"]==g.width*g.height,(R["rcx"],g.width,g.height); g.bg=argb(R["rax"]); g.svg=[f'<rect width="{g.width}" height="{g.height}" fill="{g.bg}"/>']; R["rcx"]=0
        elif op in("cmovg","cmovl"): z=o[0][2]; put(o[0],z,get(o[1],z) if CC[op[4:]]() else get(o[0],z))
        elif op=="mul": z=size(o); assert z==4; v=get(o[0],4)*(R["rax"]&0xffffffff); R["rax"]=v&0xffffffff; R["rdx"]=v>>32
        elif op=="repstos":
            for i in range(R["rcx"]): wr(R["rdi"],8,R["rax"]);R["rdi"]+=8
            R["rcx"]=0
        elif op=="bswap": put(o[0],4,int.from_bytes(get(o[0],4).to_bytes(4,"little"),"big"))
        elif op=="sar": z=size(o);c=get(o[1],1) if len(o)>1 else 1;r=sx(get(o[0],z),z)>>c;put(o[0],z,r);zs(r&((1<<8*z)-1),z)
        elif op=="call" and o[0][0]=="r":
            assert get(o[0],8)==DPIFN; push(n); push(0); R["rsp"]+=8; api("GetDpiForWindow"); a=rd(R["rsp"],8); R["rsp"]+=8
        elif op=="call": push(n); a=o[0][1]
        elif op=="ret": a=rd(R["rsp"],8);R["rsp"]+=8
        elif op=="jmp":
            api(imp[ea(o[0])]); a=rd(R["rsp"],8);R["rsp"]+=8
        elif op=="nop": pass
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
g=G(); g.t=1000; g.h={}; g.nh=0x100; g.frame=None; g.inv=False; g.quit=None; g.destroyed=False; g.made={}; g.live=set(); g.log=[]; g.reg={}
# Экран: точек на дюйм, рабочая область; OLD — Windows без GetDpiForWindow
g.dpi=int(os.environ.get("DPI","96")); g.work=[int(v) for v in os.environ.get("WORK","0,0,2560,1400").split(",")]; OLD="OLD" in os.environ
g.win=None; g.path=[]; g.pending=False; g.shown=False; g.fonts=set(); g.zoomed=0
def nc(): return 16*g.dpi//96,39*g.dpi//96                 # рамка и заголовок
def client(): w,h=nc(); return g.win[2]-w,g.win[3]-h
def rect(a,*v):
    for i,x in enumerate(v): wr(a+4*i,4,x)
def fl(v): return struct.unpack("<f",struct.pack("<I",v&0xffffffff))[0]
argb=lambda c:"#%06x"%(c&0xffffff)
def H(kind,*v): g.nh+=4; g.h[g.nh]=(kind,)+v; return g.nh
def s32(v): return sx(v&0xffffffff,4)
css=lambda c:"#%02x%02x%02x"%(c&255,c>>8&255,c>>16&255)
def api(name):
    assert R["rsp"]%16==8,("выравнивание стека",name)
    A=[R["rcx"],R["rdx"],R["r8"],R["r9"]]; st=R["rsp"]+0x28; S=lambda i:rd(st+8*i,8); r=1
    if name=="CreateFontW": assert s32(A[0])<0; r=H("font",-s32(A[0]),S(0)&0xffffffff,ws(S(9))); assert S(4)==1; g.log.append(g.h[r]); g.fonts.add(r)
    elif name=="GetTickCount64": r=g.t
    elif name=="GetModuleHandleW":
        r=BASE
        if A[0]: assert ws(A[0])=="user32.dll"; r=0x7ffa0000
    elif name=="GetProcAddress": assert A[0]==0x7ffa0000 and cs(A[1]-BASE)=="GetDpiForWindow"; r=0 if OLD else DPIFN
    elif name=="GetDpiForWindow": assert A[0]==g.hwnd; r=g.dpi
    elif name=="GetDC": assert A[0]==0; r=H("dc"); g.live.add(r)
    elif name=="GetDeviceCaps": assert A[0] in g.live and A[1]==88; r=g.dpi
    elif name=="ReleaseDC": g.live.remove(A[1])
    elif name in("LoadIconW","LoadCursorW"): assert A[0]==0 and A[1]==32512; r=H(name)
    elif name=="RegisterClassExW":
        c=A[0]; assert rd(c,4)==80; g.proc=rd(c+8,8); g.cls=ws(rd(c+64,8)); assert rd(c+56,8)==0 and rd(c+16,8)==0 and rd(c+24,8)==BASE
    elif name=="GetWindowRect": x,y,w,h=g.win; rect(A[1],x,y,x+w,y+h)
    elif name=="GetClientRect": rect(A[1],0,0,*client())
    elif name=="MonitorFromWindow": assert A[1]==2; r=0x10001
    elif name=="GetMonitorInfoW": assert A[0]==0x10001 and rd(A[1],4)==40; rect(A[1]+4,0,0,g.work[2],g.work[3]+48,*g.work)
    elif name=="IsZoomed": r=g.zoomed
    elif name=="SetViewportOrgEx": assert A[0]==g.mem and A[3]==0; g.org=(s32(A[1]),s32(A[2])); assert min(g.org)>=0
    elif name=="ShowWindow": assert A[1]==10; g.shown=True; g.inv=True
    elif name=="CreateWindowExW":
        assert ws(A[1])==g.cls and s32(S(0))==s32(S(1))==-2**31 and not A[3]&0x10000000; g.log.append(("window",ws(A[2]),hex(A[3]))); g.win=[26,26,s32(S(2)),s32(S(3))]; r=g.hwnd=H("wnd")
        call(g.proc,r,0x81,0,0)
    elif name=="SetWindowPos":
        f=S(2)&0xffffffff; assert A[0]==g.hwnd and f in(0x14,0x15,0x16)
        if not f&2: g.win[:2]=s32(A[2]),s32(A[3])
        if not f&1: g.win[2:]=max(s32(S(0)),300),max(s32(S(1)),360)
        g.width,g.height=client(); g.inv=g.shown
        call(g.proc,A[0],0x47,0,0); call(g.proc,A[0],5,0,0)
    elif name=="SetTimer": assert A[0]==g.hwnd and A[3]==0; g.log.append(("timer",A[2]))
    elif name=="GetMessageW": r=g.pump(A[0])
    elif name=="TranslateMessage": pass
    elif name=="DispatchMessageW": call(g.proc,rd(A[0],8),rd(A[0]+8,4),rd(A[0]+16,8),rd(A[0]+24,8))
    elif name=="DefWindowProcW": r=1
    elif name=="BeginPaint": g.inv=False; wr(A[1],8,1); wr(A[1]+64,8,0); r=H("dc"); g.live.add(r)
    elif name=="CreateCompatibleDC": r=H("dc"); g.live.add(r); g.sel={"brush":None,"pen":None,"font":None,"bmp":1}; g.svg=[]; g.mem=r
    elif name=="CreateDIBSection":
        b=A[1]; assert A[0]==g.mem and rd(b,4)==40 and s32(rd(b+4,4))==g.width and s32(rd(b+8,4))==-g.height and rd(b+12,4)==0x200001 and rd(b+16,8)==0 and A[2]&0xffffffff==0 and S(0)==S(1)==0
        r=H("bmp"); g.live.add(r); wr(A[3],8,0x5550000)
    elif name=="SelectObject":
        if A[1]==1: g.sel["bmp"]=1; r=2
        else: k=g.h[A[1]][0]; assert A[0]==g.mem; r=g.sel[k] or 1; g.sel[k]=A[1]
    elif name in("SetBkMode",): assert A[1]==1
    elif name=="SetTextColor": g.tc=css(A[1])
    elif name=="GdiplusStartup": assert rd(A[1],4)==1 and rd(A[1]+8,8)==rd(A[1]+16,8)==0 and A[2]==0; wr(A[0],8,77); g.plus=True; r=0
    elif name.startswith("Gdip"):
        assert g.plus; r=0
        if name=="GdipCreateSolidFill": g.fill=H("fill"); wr(A[1],8,g.fill)
        elif name=="GdipCreatePath": assert A[0]&0xffffffff==0; g.gpath=H("path"); wr(A[1],8,g.gpath)
        elif name=="GdipCreateBitmapFromScan0": ox,oy=g.org; g.gw,g.gh=s32(A[0]),s32(A[1]); assert [s32(v) for v in A[2:]]==[4*g.width,0x22009] and S(0)==0x5550000+4*(oy*g.width+ox) and ox+g.gw<=g.width and oy+g.gh<=g.height and 0<=g.width-g.gw-2*ox<=1 and 0<=g.height-g.gh-2*oy<=1; g.img=H("img"); g.live.add(g.img); wr(S(1),8,g.img)
        elif name=="GdipDisposeImage": assert A[0]==g.img and g.gfx not in g.live; g.live.remove(A[0])
        elif name=="GdipGetImageGraphicsContext": assert A[0]==g.img; g.gfx=H("gfx"); g.live.add(g.gfx); wr(A[1],8,g.gfx); g.aa=g.half=False
        elif name=="GdipResetPath": assert A[0]==g.gpath; g.path=[]
        elif name=="GdipAddPathArcI": assert A[0]==g.gpath and fl(S(2))==90; g.path.append((s32(A[1]),s32(A[2]),s32(A[3]),s32(S(0)),fl(S(1))))
        elif name=="GdipAddPathBeziers": assert A[0]==g.gpath and A[2]&0xffffffff==58; g.path=[(fl(rd(A[1]+8*i,4)),fl(rd(A[1]+8*i+4,4))) for i in range(58)]
        elif name=="GdipSetSolidFillColor": assert A[0]==g.fill and A[1]>>24==0xff; g.fc=argb(A[1])
        else:
            assert A[0]==g.gfx and g.gfx in g.live
            if name=="GdipSetSmoothingMode": assert A[1]==4; g.aa=True
            elif name=="GdipSetPixelOffsetMode": assert A[1]==4; g.half=True
            elif name=="GdipDeleteGraphics": g.live.remove(A[0])
            elif name=="GdipFlush": assert A[1]==1; g.pending=False
            elif name=="GdipFillRectangleI": assert A[1]==g.fill; g.pending=True; g.shape(s32(A[2]),s32(A[3]),s32(S(0)),s32(S(1)),0)
            elif name=="GdipFillPath":
                assert A[1]==g.fill and A[2]==g.gpath and g.aa and g.half; g.pending=True
                if len(g.path)==58: g.cell(g.path)
                else: g.round(g.path)
            else: raise Exception("нет заглушки "+name)
    elif name=="TextOutW":
        assert not g.pending and g.sel["font"] in g.fonts; f=g.h[g.sel["font"]]; s=ws(A[3],S(0)&0xffffffff); y=s32(A[2])+g.org[1]
        g.svg.append(f'<text x="{s32(A[1])+g.org[0]}" y="{y+f[1]*1.07:.1f}" font-size="{f[1]}" font-weight="{f[2]}" font-family="{"Menlo" if f[3]=="Consolas" else "Helvetica"}" fill="{g.tc}">{s}</text>'); 
    elif name=="BitBlt":
        assert [s32(x) for x in A[1:4]]==[0,0,g.width] and s32(S(0))==g.height and S(1)==g.mem and g.gfx not in g.live and (s32(S(2)),s32(S(3)))==(-g.org[0],-g.org[1]) and S(4)==0xCC0020; g.frame=list(g.svg)
    elif name in("DeleteObject","DeleteDC"): g.live.discard(A[0]); g.fonts.discard(A[0])
    elif name=="EndPaint": g.live={x for x in g.live if g.h[x][0]!="dc" or x==g.mem and False}
    elif name=="InvalidateRect": g.inv=True
    elif name=="DestroyWindow": g.destroyed=True; call(g.proc,A[0],2,0,0)
    elif name=="PostQuitMessage": g.quit=A[0]
    elif name=="RegGetValueW":
        assert A[0]==0xffffffff80000001 and A[3]==8 and S(0)==0
        v=g.reg.get((ws(A[1]),ws(A[2]))); r=2
        if v is not None:
            assert rd(S(2),4)>=len(v); r=0; wr(S(2),4,len(v))
            for i,b in enumerate(v): wr(S(1)+i,1,b)
    elif name=="RegSetKeyValueW":
        assert A[0]==0xffffffff80000001 and A[3]==3; r=0
        g.reg[ws(A[1]),ws(A[2])]=bytes(rd(S(0)+i,1) for i in range(S(1)&0xffffffff))
    elif name=="ExitProcess": raise SystemExit(A[0])
    else: raise Exception("нет заглушки "+name)
    # как настоящая Windows: портим изменяемые регистры и теневое место
    for q in("rcx","rdx","r8","r9","r10","r11","xmm0","xmm1","xmm2","xmm3","xmm4","xmm5"): R[q]=random.getrandbits(64)
    sp=R["rsp"]
    for i in range(4): wr(sp+8+8*i,8,random.getrandbits(64))
    R["rax"]=r&M64
DATA=SEC[".data"]; OFF=DATA-BASE; BOARD=112; SAVE=752; BOARD2=816
def st(o): return s32(rd(DATA+o,4))
def state(o=0):       # o=SAVE — другой игрок
    return dict(p=st(o),r=st(o+4),x=st(o+8),y=st(o+12),next=st(o+16),score=st(o+20),lines=st(o+24),level=st(o+28),over=st(36),pause=st(40),mode=st(44),player=st(60),rec=[st(64+4*i) for i in range(4)],loser=st(84),wins=[st(88),st(92)])
def board(o=BOARD): w=st(56); return [list(IMG[OFF+o+w*i:OFF+o+w*(i+1)]) for i in range(20)]
def save(f):
    open(f,"w").write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{g.width}" height="{g.height}">'+"".join(g.frame)+"</svg>")
def rnd(path):
    (x,y,d,d1,a),(x2,y1,*_,b),(x3,y2,*_,c),(x4,y3,*_,e)=path
    assert (a,b,c,e)==(180,270,0,90) and all(q[2]==q[3]==d for q in path) and x==x4 and y==y1 and x2==x3 and y2==y3 and d>0
    g.shape(x,y,x2+d-x,y2+d-y,d)
g.round=rnd
turned=set()             # формы, для которых поворот уже проверен
def cell(p):          # ячейка: квадрат с целыми краями, не меняется при повороте на 90°
    x0,x1=min(q[0] for q in p),max(q[0] for q in p); y0,y1=min(q[1] for q in p),max(q[1] for q in p); w=x1-x0
    assert abs(w-(y1-y0))<.01 and all(abs(v-round(v))<.01 for v in(x0,y0,w)) and w>0,(x0,y0,x1,y1)
    k=tuple((a-x0,b-y0) for a,b in p)
    assert k in turned or all(min(abs(q[0]-t[0])+abs(q[1]-t[1]) for t in p)<.01 for q in [((x0+x1)/2-b+(y0+y1)/2,(y0+y1)/2+a-(x0+x1)/2) for a,b in p])
    turned.add(k); ox,oy=g.org; assert x0>-.01 and y0>-.01 and x1<g.gw+.01 and y1<g.gh+.01
    f=lambda q:f"{q[0]+ox:.3f} {q[1]+oy:.3f}"
    g.svg.append(f'<path fill="{g.fc}" d="M{f(p[0])}'+"".join("C"+" ".join(f(q) for q in p[i:i+3]) for i in range(1,58,3))+'Z"/>')
g.cell=cell
def shape(x,y,w,h,d):
    assert w>=d and h>=d and w>0 and h>0 and 0<=x and 0<=y and x+w<=g.gw and y+h<=g.gh,(x,y,w,h,d)
    x+=g.org[0]; y+=g.org[1]
    g.svg.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{d/2}" fill="{g.fc}"/>')
g.shape=shape
def start(script):
    it=script()
    def pump(m):
        if g.quit is not None: return 0
        if g.inv: msg,w,lp=0xF,0,0
        else: msg,w,*l=next(it); lp=l[0] if l else 0
        for i in range(6): wr(m+8*i,8,0)
        wr(m,8,g.hwnd);wr(m+8,4,msg);wr(m+16,8,w);wr(m+24,8,lp); return 1
    g.pump=pump; R["rsp"]=SB+0xF008
    try: run(BASE+ep)
    except SystemExit as e: return e.code
