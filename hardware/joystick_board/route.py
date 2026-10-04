"""Grid router for the CoCo joystick board.

A* on a 0.25 mm grid over two layers.  Pads block both layers because every
part here is through-hole; a layer change costs the same as 40 grid steps, so
the router only uses the back side when the front is genuinely blocked.
GND is not routed -- it is a poured zone on both layers.

Two keepout grids are built, because a via needs more room than a track:

  trk   pad copper + CLR + TRK/2.  A cell inside one net's margin belongs to
        that net; a cell inside two different nets' margins is unusable, and
        so is anything near a pad that carries no net.
  via   pad copper + CLR + VIA/2, and hard-blocked for *every* pad including
        the net's own.  That is what stops a layer change landing on top of
        the pad it is trying to reach -- co-located drills the fab would
        reject even though the copper is all one net.
"""
import pcbnew, heapq
MM=pcbnew.FromMM; TOMM=pcbnew.ToMM
GRID=0.25; CLR=0.20; TRK=0.3; PWR=0.3; VIA_COST=40; EDGE=1.0
# EDGE was 1.5 while the board was 90 x 85 and nothing had to be flush with an
# edge.  It cannot be now: the Tang Nano's two pad rows are walls -- 2.54 mm
# pitch on 1.7 mm pads leaves 0.14 mm between them once clearance is taken,
# less than one grid cell, and through-hole pads block both layers -- so every
# net reaching its west row has to go round the end of the module.  With the
# module flush north and south, those corridors are all there is, and 1.5 mm
# of edge keepout closed them.  1.0 mm is still twice what any fab asks for.
VIA_W=0.8; VIA_D=0.4
W,H=90.0,85.0
NX,NY=int(W/GRID)+1,int(H/GRID)+1

def resize(w,h):
    """build_pcb.py owns the board outline, so it owns the grid too.  These
    were duplicated constants until the board was reshaped and the router
    carried on planning against the old 90 x 85 rectangle, happily routing
    into space that no longer existed."""
    global W,H,NX,NY
    W,H = w,h
    NX,NY = int(W/GRID)+1, int(H/GRID)+1

def _cells(bb,m):
    x0,y0=TOMM(bb.GetLeft())-m,TOMM(bb.GetTop())-m
    x1,y1=TOMM(bb.GetRight())+m,TOMM(bb.GetBottom())+m
    for ix in range(max(0,int(x0/GRID)),min(NX,int(x1/GRID)+1)):
        for iy in range(max(0,int(y0/GRID)),min(NY,int(y1/GRID)+1)):
            yield ix,iy

def build(b, net_names):
    trk=[[-1]*NY for _ in range(NX)]            # -1 free, net index, or -2 blocked
    via=[[-1]*NY for _ in range(NX)]
    for fp in b.GetFootprints():
        for p in fp.Pads():
            n=p.GetNetname(); ni=net_names.index(n) if n in net_names else -2
            bb=p.GetBoundingBox()
            for ix,iy in _cells(bb,CLR+TRK/2):
                cur=trk[ix][iy]
                if cur==-1: trk[ix][iy]=ni
                elif cur!=ni: trk[ix][iy]=-2
            for ix,iy in _cells(bb,CLR+VIA_W/2): via[ix][iy]=-2
    # A footprint's own keep-out rule areas.  The Pico carries one at the end
    # away from its USB socket (the antenna end on a Pico W); while that end
    # faced the north edge no route wanted to cross it, and once the module
    # was turned round (2026-09-28) the ground route ran straight through it
    # and DRC flagged items_not_allowed.  The areas are rectangles, so the
    # bounding box is exact.
    for fp in b.GetFootprints():
        for z in fp.Zones():
            if not z.GetIsRuleArea(): continue
            bb=z.GetBoundingBox()
            if z.GetDoNotAllowTracks():
                for ix,iy in _cells(bb,CLR+TRK/2): trk[ix][iy]=-2
            if z.GetDoNotAllowVias():
                for ix,iy in _cells(bb,CLR+VIA_W/2): via[ix][iy]=-2
    e=int(EDGE/GRID)
    for ix in range(NX):
        for iy in range(NY):
            if ix<e or iy<e or ix>=NX-e or iy>=NY-e:
                if trk[ix][iy]==-1: trk[ix][iy]=-2
                via[ix][iy]=-2
    return trk,via

def astar(owner, used, ni, start, goal):
    trk,viagrid=owner
    (sx,sy,sl)=start; (gx,gy,gl)=goal
    def ok(x,y,l):
        if not(0<=x<NX and 0<=y<NY): return False
        o=trk[x][y]
        if o!=-1 and o!=ni: return False
        u=used[l][x][y]
        return u==-1 or u==ni or (x,y)in((sx,sy),(gx,gy))
    h=lambda x,y,l: abs(x-gx)+abs(y-gy)+(VIA_COST if l!=gl else 0)
    openq=[(h(sx,sy,sl),0,(sx,sy,sl))]; came={}; g={(sx,sy,sl):0}
    while openq:
        _,gc,cur=heapq.heappop(openq)
        if cur==(gx,gy,gl):
            path=[cur]
            while path[-1] in came: path.append(came[path[-1]])
            return path[::-1]
        if gc>g.get(cur,1e9): continue
        x,y,l=cur
        nbrs=[(x+1,y,l,1),(x-1,y,l,1),(x,y+1,l,1),(x,y-1,l,1)]
        if viagrid[x][y]!=-2: nbrs.append((x,y,1-l,VIA_COST))
        for nx,ny,nl,c in nbrs:
            if not ok(nx,ny,nl): continue
            ng=gc+c
            if ng<g.get((nx,ny,nl),1e9):
                g[(nx,ny,nl)]=ng; came[(nx,ny,nl)]=cur
                heapq.heappush(openq,(ng+h(nx,ny,nl),ng,(nx,ny,nl)))
    return None

def _stamp(used,x,y,l,m,ni):
    for dx in range(-m,m+1):
        for dy in range(-m,m+1):
            if 0<=x+dx<NX and 0<=y+dy<NY and used[l][x+dx][y+dy]==-1:
                used[l][x+dx][y+dy]=ni

def mark(used,path,ni=0):
    # a later 0.3 mm trace must keep CLR from this one, so centres stay
    # TRK/2 + CLR + TRK/2 = 0.5 mm apart, which is two cells.  A via is wider,
    # so its cell claims three on both layers.
    for i,(x,y,l) in enumerate(path):
        _stamp(used,x,y,l,2,ni)
        if i+1<len(path) and path[i+1][2]!=l:
            for ll in (0,1): _stamp(used,x,y,ll,3,ni)

def emit(b,path,net,width):
    LAY=[pcbnew.F_Cu,pcbnew.B_Cu]
    runs=[]; cur=[path[0]]
    for p in path[1:]:
        if p[2]!=cur[-1][2]: runs.append(cur); cur=[p]
        else: cur.append(p)
    runs.append(cur)
    for i,run in enumerate(runs):
        pts=[run[0]]
        for j in range(1,len(run)-1):
            a,c=run[j-1],run[j+1]
            if not((a[0]==c[0]) or (a[1]==c[1])): pts.append(run[j])
        pts.append(run[-1])
        # collapse collinear
        simp=[pts[0]]
        for p in pts[1:]:
            if len(simp)>=2:
                a,bb2=simp[-2],simp[-1]
                if (a[0]==bb2[0]==p[0]) or (a[1]==bb2[1]==p[1]): simp[-1]=p; continue
            simp.append(p)
        for a,c in zip(simp,simp[1:]):
            t=pcbnew.PCB_TRACK(b); t.SetStart(pcbnew.VECTOR2I(MM(a[0]*GRID),MM(a[1]*GRID)))
            t.SetEnd(pcbnew.VECTOR2I(MM(c[0]*GRID),MM(c[1]*GRID)))
            t.SetWidth(MM(width)); t.SetLayer(LAY[a[2]]); t.SetNet(net); b.Add(t)
        if i<len(runs)-1:
            v=pcbnew.PCB_VIA(b); p=runs[i][-1]
            v.SetPosition(pcbnew.VECTOR2I(MM(p[0]*GRID),MM(p[1]*GRID)))
            v.SetDrill(MM(VIA_D)); v.SetWidth(MM(VIA_W)); v.SetNet(net); b.Add(v)
