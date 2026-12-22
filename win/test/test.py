import sim; from sim import *
import sys
K=lambda c:(0x100,c); T=(0x113,1); PAINT=(0xF,0)
def script():
    s=state(); print("старт",s); yield PAINT; save("1start.svg")
    y=s["y"]
    for i in range(49): g.t+=16; yield T
    print("784 мс: y",state()["y"]); assert state()["y"]==y
    g.t+=16; yield T; print("800 мс: y",state()["y"]); assert state()["y"]==y+1
    for vk,n,f in((0x25,"←",("x",-1)),(0x27,"→",("x",1)),(0x41,"A",("x",-1)),(0x44,"D",("x",1)),(0x28,"↓",("y",1)),(0x53,"S",("y",1))):
        a=state(); yield K(vk); b=state(); assert b[f[0]]-a[f[0]]==f[1],n
    for vk in(0x26,0x57): a=state(); yield K(vk); b=state(); assert b["r"]==(a["r"]+1)%4
    assert state()["score"]==2
    yield K(0x50); a=state(); assert a["pause"]==1; g.t+=5000; yield T; yield K(0x41); assert state()==a; yield PAINT; save("2pause.svg"); yield K(0x50); assert state()["pause"]==0
    print("клавиши, пауза: ок",state())
    # линии: 1..4 полных ряда с дырой под палку
    for n,pts in((1,100),(2,300),(3,500),(4,800)):
        for i in range(200): wr(DATA+64+i,1,0)
        for r in range(20-n,20):
            for c in range(10): wr(DATA+64+10*r+c,1,0 if c==9 else 5)
        wr(DATA+64+10*(19-n),1,3)     # метка над рядами
        wr(DATA,4,0);wr(DATA+4,4,1);wr(DATA+8,4,7);wr(DATA+12,4,0)
        wr(DATA+20,4,0); lv=state()["level"]; L=state()["lines"]
        yield K(0x20); s=state(); b=board()
        print(n,"линии:",s["score"],"ур.",s["level"],"всего",s["lines"]); assert s["lines"]==L+n and s["score"]==pts*lv+2*16
        assert b[19][0]==3 and sum(map(bool,sum(b,[])))==1+4-n
    assert state()["level"]==2; yield PAINT; save("3lines.svg")
    # случайная игра с проверкой инвариантов
    games=0; seen=set()
    for i in range(6000):
        g.t+=random.choice((5,16,200)); s=state(); seen.add(s["p"])
        assert 0<=s["p"]<7 and 0<=s["next"]<7 and all(v<8 for r in board() for v in r) and not any(all(r) for r in board())
        if s["over"]:
            if games==0: yield PAINT; save("4over.svg"); yield K(0x41); assert state()["over"]
            games+=1; yield K(0x52); assert not state()["over"] and state()["score"]==0
        else: yield random.choice((T,K(0x41),K(0x44),K(0x57),K(0x53),K(0x20),(0x14,0),(0x200,5)))
    print("случайная игра: партий",games,"фигуры",sorted(seen),"незакрытых объектов",len(g.live)); assert not g.live and games>5
    yield K(0x51); assert 0
rc=start(script); print("выход Q: код",rc,"инструкций",sim.steps); print(*g.log,sep="\n")
