# Масштаб экрана и размер окна: python3 dpi.py ../kaskad.exe — запускает себя для каждого случая.
import os,re,sys,subprocess
CASES=[("96","0,0,1920,1040",28,""),("120","0,0,1920,1032",35,""),("144","0,0,2560,1368",42,""),("168","0,0,1920,1032",43,""),
       ("192","0,0,3840,2064",56,""),("120","0,0,1366,728",30,""),("144","1920,0,4480,1400",42,""),("144","0,0,2560,1368",42,"1")]
if "DPI" not in os.environ:
    ps=[]
    for d,w,c,old in CASES:
        e=dict(os.environ,DPI=d,WORK=w,WANT=str(c)); e.update({"OLD":"1"} if old else {})
        ps.append(subprocess.Popen([sys.executable,__file__,sys.argv[1]],env=e))
    sys.exit(max(p.wait() for p in ps))
from sim import *
import sim
C=lambda:st(1440); S=lambda v:(v*C()+14)//28
def check(w):
    assert (g.width,g.height)==(S(w),S(624)),(g.width,g.height,C()); assert g.win[3]<=g.work[3]-g.work[1]; assert len(g.fonts)==7
def script():
    assert C()==int(os.environ["WANT"]),C(); check(530); x,y,w,h=g.win
    assert abs(x-g.work[0]-(g.work[2]-x-w))<=1 and abs(y-g.work[1]-(g.work[3]-y-h))<=1 and g.shown
    yield 0xF,0
    for m,w in((1,530),(2,850),(3,698)):
        yield 0x100,0x4D
        assert st(44)==m; check(w); yield 0xF,0; save(f"dpi{g.dpi}-{C()}-{m}.svg")
    # клетки одинаковые: ширины всех фигур на поле совпадают
    assert st(56)==16; yield 0x100,0x20; yield 0xF,0
    def size(w,h):               # пользователь тянет край окна
        g.win[2:]=[w+nc()[0],h+nc()[1]]; g.width,g.height=w,h; g.inv=True
    for m,want in((3,698),(0,530),(2,850)):
        while st(44)!=m: yield 0x100,0x50; yield 0x100,0x4D
        for w,h in((300,360),(want,624),(want*2,1248),(2500,700),(333,1300),(1001,801),(want+13,640)):
            size(w,h); yield 0xF,0; c=C(); assert c>=1 and S(want)<=w and S(624)<=h,(w,h,c)
            q=[int(re.search(r' width="(\d+)"',g.frame[k])[1]) for k in(1,2)]; assert q[0]-q[1]>=2,("нет рамки",q)
            assert (want*(c+1)+14)//28>w or (624*(c+1)+14)//28>h,("мельче, чем можно",w,h,c); assert len(g.fonts)==7
        size(2000,1000); yield 0xF,0
        if m==2: save(f"size{g.dpi}.svg")
    P=SB+0xF800; rect(P,*[0]*10); yield 0x24,0,P; assert (rd(P+24,4),rd(P+28,4))==(300,360)
    # развёрнутое на весь экран окно при смене режима не меняется
    g.zoomed=1; w=list(g.win); yield 0x100,0x50; yield 0x100,0x4D; yield 0xF,0; assert g.win==w and st(44)==3; g.zoomed=0
    # окно у правого края: в дуэли становится шире и придвигается, чтобы поместиться
    while st(44)!=1: yield 0x100,0x50; yield 0x100,0x4D
    size(530,624); g.win[0]=g.work[2]-g.win[2]; yield 0xF,0; yield 0x100,0x50; yield 0x100,0x4D
    assert st(44)==2 and g.win[0]+g.win[2]<=g.work[2] and g.win[0]>=g.work[0] and C()==28; yield 0xF,0
    for d in(96,192,g.dpi):      # перенесли на другой экран
        o=g.dpi; c=C(); g.dpi=d; rect(P,100,50,900,900); yield 0x2E0,d<<16|d,P
        assert g.win[:2]==[100,50] and g.win[3]<=g.work[3]-g.work[1] and C()<=(c*d+o//2)//o; yield 0xF,0; assert len(g.fonts)==7
    yield 0xF,0
    yield 0x100,0x51
rc=start(script); assert rc==0 and not g.live; print("масштаб",g.dpi*100//96,"%, экран",os.environ["WORK"],"клетка",os.environ["WANT"],"старая Windows" if OLD else "","— ок")
