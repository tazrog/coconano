#!/usr/bin/env python3
"""Port of XRoar 1.12.1 mc6883.c VDG address counters.

Prints the address pattern for every SAM V x VDG bytes-per-line pair; mc6847.v
takes its row height and row step from this table (see its "Per-mode
geometry" comment).   python3 tools/sam_vcounter.py
"""
# Faithful port of XRoar 1.12.1 mc6883.c VDG address counters
B15_5,YDIV4,YDIV3,YDIV2,B4,XDIV3,XDIV2,B3_0,GROUND=range(9)
INIT=[(B4,2048,0),(YDIV3,4,2),(B4,3,2),(B4,2,1),(B3_0,2,1),(B3_0,3,2),(B3_0,2,1),(-1,16,8),(-1,0,0)]
DIV1,DIV2,DIV3,DIV12=range(4); CLRN,CLR3,CLR4=range(3)
YD=[DIV12,DIV1,DIV3,DIV1,DIV2,DIV1,DIV1,DIV1]
XD=[DIV1,DIV3,DIV1,DIV2,DIV1,DIV1,DIV1,DIV1]
HC=[CLR4,CLR3,CLR4,CLR3,CLR4,CLR3,CLR4,CLRN]
class VC:
    def __init__(s,i): s.input_from,s.val_mod,s.out_mask=INIT[i]; s.value=0; s.input=False; s.output=False
class SAM:
    def __init__(s,V):
        s.vc=[VC(i) for i in range(9)]; s.V=V
        s.vc[B15_5].input_from={DIV12:YDIV4,DIV3:YDIV3,DIV2:YDIV2,DIV1:B4}[YD[V]]
        s.vc[B4].input_from={DIV3:XDIV3,DIV2:XDIV2,DIV1:B3_0}[XD[V]]
        s.clr=HC[V]
    def update(s,i):
        c=s.vc[i]; ni=bool(s.vc[c.input_from].output)
        if ni!=c.input:
            c.input=ni
            if not ni: s.set(i,(c.value+1)%c.val_mod)
    def set(s,i,val):
        c=s.vc[i]; c.value=val; c.output=bool(val & c.out_mask)
        for j in range(7):
            if s.vc[j].input_from==i: s.update(j)
    def hsync(s):
        v=s.vc
        if s.clr==CLR4:
            v[B3_0].value=0; v[B3_0].output=False; v[XDIV3].input=False; v[XDIV2].input=False
            v[B4].input=False; v[B4].value=0; v[B4].output=False
            for i in (YDIV2,YDIV3,YDIV4,B15_5): s.update(i)
        elif s.clr==CLR3:
            v[B3_0].value=0; v[B3_0].output=False
            for i in (XDIV2,XDIV3,B4): s.update(i)
    def fsync(s,F=0):
        for i in (B3_0,XDIV2,XDIV3,B4,YDIV2,YDIV3,YDIV4,B15_5):
            s.vc[i].input=False; s.vc[i].value=0; s.vc[i].output=False
        s.vc[B15_5].value=F>>5
    def bytes_(s,n):
        b=s.vc[B3_0].value
        addr=(s.vc[B15_5].value<<5)|(s.vc[B4].value<<4)|b
        if b+n<16: s.set(B3_0,b+n); return addr,n
        n=16-b; s.set(B3_0,15); s.set(B3_0,0); return addr,n
def frame(V, nb, lines=192):
    s=SAM(V); s.fsync()
    # XRoar: FS rises at scanline 0, active lines 38..229; hsync at every line start
    out=[]
    for ln in range(262):
        s.hsync()
        if 38<=ln<230:
            addrs=[]; need=nb
            while need>0:
                a,n=s.bytes_(1)   # one byte at a time
                addrs.append(a); need-=n
            out.append(addrs)
    return out
if __name__=='__main__':
    for V in range(8):
        for nb in (16,32):
            f=frame(V,nb)
            rows=[(r[0],r[-1]) for r in f]
            # compress: distinct row starts and repeat count
            starts=[r[0] for r in f]
            rep=1
            while rep<len(starts) and starts[rep]==starts[0]: rep+=1
            print(f"V={V} bytes/line={nb}: line0 {f[0][:4]}..{f[0][-1]}  line1 {f[1][0]}..{f[1][-1]}  line{rep} {f[rep][0]}..{f[rep][-1]}  rep={rep}  last line {f[-1][0]}..{f[-1][-1]}  span={max(max(r) for r in f)+1}")
