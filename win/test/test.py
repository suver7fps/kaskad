import sim; from sim import *
import sys,os
K=lambda c:(0x100,c); UP=lambda c:(0x101,c); T=(0x113,1); PAINT=(0xF,0)
KEY=('Software\\Kaskad','Records'); saved=lambda: list(struct.unpack('<4I',g.reg[KEY]))[:2]
g.reg[KEY]=struct.pack('<2I',150,7)      # запись прежней версии: два числа
def script():
    assert state()['rec']==[150,7,0,0]
    s=state(); print("старт",s); yield PAINT; save("1start.svg")
    y=s["y"]
    for i in range(49): g.t+=16; yield T
    print("784 мс: y",state()["y"]); assert state()["y"]==y
    g.t+=16; yield T; print("800 мс: y",state()["y"]); assert state()["y"]==y+1
    for vk,n,f in((0x25,"←",("x",-1)),(0x27,"→",("x",1)),(0x41,"A",("x",-1)),(0x44,"D",("x",1)),(0x28,"↓",("y",1)),(0x53,"S",("y",1))):
        a=state(); yield K(vk); b=state(); yield UP(vk); assert b[f[0]]-a[f[0]]==f[1],n
    for vk in(0x26,0x57): a=state(); yield K(vk); b=state(); yield UP(vk); assert b["r"]==(a["r"]+1)%4
    assert state()["score"]==2
    yield K(0x50); a=state(); assert a["pause"]==1; g.t+=5000; yield T; yield K(0x41); yield UP(0x41); assert state()==a; yield PAINT; save("2pause.svg"); yield K(0x50); assert state()["pause"]==0
    print("клавиши, пауза: ок",state())
    # линии: 1..4 полных ряда с дырой под палку
    for n,pts in((1,100),(2,300),(3,500),(4,800)):
        for i in range(200): wr(DATA+BOARD+i,1,0)
        for r in range(20-n,20):
            for c in range(10): wr(DATA+BOARD+10*r+c,1,0 if c==9 else 5)
        wr(DATA+BOARD+10*(19-n),1,3)     # метка над рядами
        wr(DATA,4,0);wr(DATA+4,4,1);wr(DATA+8,4,7);wr(DATA+12,4,0)
        wr(DATA+20,4,0); lv=state()["level"]; L=state()["lines"]
        yield K(0x20); s=state(); b=board()
        print(n,"линии:",s["score"],"ур.",s["level"],"всего",s["lines"]); assert s["lines"]==L+n and s["score"]==pts*lv+2*16
        assert b[19][0]==3 and sum(map(bool,sum(b,[])))==1+4-n
    assert state()["level"]==2; yield PAINT; save("3lines.svg")
    # режим: в разгар игры M сначала ставит паузу, вторая M — новая игра без ускорения
    old=state(); assert old["rec"][0]==150
    yield K(0x4D); s=state(); assert s["pause"]==1 and s["mode"]==0 and s["score"]==old["score"]
    yield K(0x4D); s=state(); assert s["mode"]==1 and s["score"]==0 and not s["pause"] and s["rec"][:2]==[old["score"],7]==saved()
    yield PAINT; save("5steady.svg")
    wr(DATA+24,4,99)
    for i in range(190): wr(DATA+BOARD+i,1,0)
    for c in range(10): wr(DATA+BOARD+190+c,1,0 if c==9 else 5)
    wr(DATA,4,0);wr(DATA+4,4,1);wr(DATA+8,4,7);wr(DATA+12,4,0)
    yield K(0x20); s=state(); assert s["lines"]==100 and s["level"]==1 and s["score"]==132
    y=s["y"]; g.t+=799; yield T; assert state()["y"]==y; g.t+=1; yield T; assert state()["y"]==y+1
    yield K(0x50); yield K(0x4D); yield K(0x4D); yield K(0x4D); s=state(); assert s["mode"]==0 and s["rec"][:2]==[old["score"],132]==saved()
    yield K(0x4D); assert state()["mode"]==1     # счёт 0 — переключает сразу
    print("рекорд и режим: ок",saved())
    best=132
    # удержание: повтор через 12 тиков, потом каждые 3; системный повтор не считается
    yield K(0x4D); assert state()["mode"]==2 and g.width==850
    X=lambda:(state()["x"],state(SAVE)["x"]); x=X()
    yield K(0x41); yield K(0x27); assert X()==(x[0]-1,x[1]+1)      # оба держат сразу
    yield (0x100,0x41,1<<30); assert X()[0]==x[0]-1
    for i in range(11): yield T
    assert X()==(x[0]-1,x[1]+1); yield T; assert X()==(x[0]-2,x[1]+2)
    yield T; yield T; yield T; assert X()[0]==x[0]-3; yield UP(0x41); a=X()
    for i in range(6): yield T
    assert X()[0]==a[0] and X()[1]>a[1]; yield (8,0); a=X()
    for i in range(20): yield T
    assert X()==a; print("удержание клавиш: ок")
    # дуэль: одинаковые фигуры, n линий → n-1 серых рядов сопернику
    def fresh():
        yield K(0x50); yield K(0x4D); yield K(0x4D); yield K(0x4D); yield K(0x4D)
        assert state()["mode"]==2 and not state()["pause"]
    yield from fresh(); a,b=state(),state(SAVE); assert a==b and a["wins"]==[0,0]
    yield PAINT; save("6duel.svg")
    for key,me,op,mb,ob in((0x20,0,SAVE,BOARD,BOARD2),(0x0D,SAVE,0,BOARD2,BOARD)):
        for n in(1,2,3,4):
            for q in(BOARD,BOARD2):
                for i in range(200): wr(DATA+q+i,1,0)
            for r in range(20-n,20):
                for c in range(9): wr(DATA+mb+10*r+c,1,5)
            wr(DATA+ob+190,1,3); L=state(me)["lines"]; o=state(op)
            for k,v in((0,0),(4,1),(8,7),(12,0)): wr(DATA+me+k,4,v)
            wr(DATA+op+12,4,17); g.t+=7; yield K(key); yield UP(key)
            b=board(ob); assert state(me)["lines"]==L+n and state(op)["lines"]==o["lines"] and state()["player"]==0
            assert b[20-n][0]==3 and all(sorted(r)==[0]+[11]*9 for r in b[21-n:]) and state(op)["y"]<=17
            if n==4 and me==0: yield PAINT; save("7garbage.svg")
    yield from fresh()
    while not state()["over"]: yield K(0x0D)
    s=state(); assert s["loser"]==1 and s["wins"]==[1,0]; yield PAINT; save("8won.svg"); yield K(0x52); assert not state()["over"]
    while not state()["over"]: yield K(0x20)
    s=state(); assert s["loser"]==0 and s["wins"]==[1,1] and saved()==[old["score"],132]; yield K(0x52); print("дуэль: ок")
    # вместе: поле 16 клеток, общий счёт, фигура поднимается, если место заняли
    yield K(0x4D); s=state(); assert s["mode"]==3 and g.width==698 and (s["x"],state(SAVE)["x"])==(2,10)
    for c in range(15): wr(DATA+BOARD+19*16+c,1,5)
    for k,v in((0,0),(4,1),(8,13),(12,0)): wr(DATA+SAVE+k,4,v)
    yield K(0x0D); s=state(); assert s["lines"]==1 and s["score"]==132; yield K(0x20); yield PAINT; save("9team.svg")
    for i in range(320): wr(DATA+BOARD+i,1,0)
    for o,y in((0,17),(SAVE,16)):
        for k,v in((0,1),(4,0),(8,2),(12,y)): wr(DATA+o+k,4,v)
    yield K(0x0D); assert state()["y"]<17; print("вместе: ок")
    # случайные партии: три режима по два процесса, в каждом своя копия игры
    part=None; kids=[]
    for q in(3,2,1)*2:
        sys.stdout.flush(); pid=os.fork()
        if not pid: part=q; random.seed(); break
        kids.append(pid)
    for m in(3,2):
        if m!=part: continue
        while state()["mode"]!=m:
            yield K(0x4D)
        games=0
        for i in range(1250):
            g.t+=random.choice((5,16,200)); s=state(); o=state(SAVE); assert s["player"]==0 and 0<=o["p"]<7
            for q in((BOARD,BOARD2) if m==2 else (BOARD,)): assert not any(all(r) for r in board(q)) and all(v<8 or v==11 and m==2 for r in board(q) for v in r)
            if s["over"]: games+=1; assert m==2 or s["rec"][3]>=s["score"]; yield K(0x52)
            else: yield (random.choice((0x100,0x101)),random.choice((0x41,0x44,0x57,0x53,0x20,0x25,0x27,0x26,0x28,0x0D))) if random.random()<.7 else T
        print("случайная игра, режим",m,"партий",games); assert games>0
        sys.stdout.flush(); os._exit(0)
    if part is None:
        assert all(os.waitpid(k,0)[1]==0 for k in kids),"случайные партии"
    yield (8,0)
    while state()["mode"]!=1: yield K(0x4D)
    # случайная игра с проверкой инвариантов
    games=0; seen=set()
    for i in range(2000 if part else 0):
        g.t+=random.choice((5,16,200)); s=state(); seen.add(s["p"])
        assert 0<=s["p"]<7 and 0<=s["next"]<7 and all(v<8 for r in board() for v in r) and not any(all(r) for r in board())
        if s["over"]:
            best=max(best,s["score"]); assert s["rec"][1]==best==saved()[1]
            if games==0: yield PAINT; save("4over.svg"); yield K(0x41); assert state()["over"]
            games+=1; yield K(0x52); assert not state()["over"] and state()["score"]==0
        else: yield random.choice((T,K(0x41),K(0x44),K(0x57),K(0x53),K(0x20),(0x14,0),(0x200,5)))
    if part:
        print("случайная игра: партий",games,"фигуры",sorted(seen),"незакрытых объектов",len(g.live)); assert not g.live and games>2
        sys.stdout.flush(); os._exit(0)
    assert not g.live
    wr(DATA+20,4,999999); yield K(0x51); assert 0
rc=start(script); print("выход Q: код",rc,"инструкций",sim.steps); assert saved()[1]==999999; print("рекорд при выходе сохранён"); print(*g.log,sep="\n")
