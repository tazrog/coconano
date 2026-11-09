"""Grid router for the Full CoCo board (generalised from the CoCo Nano's).

A* on a 0.25 mm grid over two layers.  Every pad is through-hole, so pads
block both layers.  GND is a poured zone and is not routed.  The grids are
flat lists (index = ix*NY + iy) because the board is 302 x 174 mm, about
840 000 cells a layer, and a search may be limited to a window round its two
ends so the short matrix links stay quick.

Two keep-out grids, as on the Nano board:
  trk  pad copper + CLR + TRK/2: a cell inside one net's margin belongs to
       that net, inside two nets' margins (or a no-net pad's) is unusable.
  via  pad copper + CLR + VIA/2, hard-blocked for every pad, the net's own
       included, so a layer change never lands on a pad.
"""
import heapq
import pcbnew

MM = pcbnew.FromMM; TOMM = pcbnew.ToMM
GRID = 0.25; CLR = 0.2; TRK = 0.3; VIA_COST = 40; EDGE = 1.0
VIA_W = 0.8; VIA_D = 0.4
W = H = 0.0; NX = NY = 0; N = 0

def resize(w, h):
    global W, H, NX, NY, N
    W, H = w, h
    NX, NY = int(W / GRID) + 1, int(H / GRID) + 1
    N = NX * NY

def _cells(x0, y0, x1, y1):
    for ix in range(max(0, int(x0 / GRID)), min(NX, int(x1 / GRID) + 2)):
        base = ix * NY
        for iy in range(max(0, int(y0 / GRID)), min(NY, int(y1 / GRID) + 2)):
            yield base + iy

def build(b, net_names):
    idx = {n: i for i, n in enumerate(net_names)}
    trk = [-1] * N
    via = [-1] * N
    for fp in b.GetFootprints():
        for p in fp.Pads():
            n = p.GetNetname(); ni = idx.get(n, -2)
            bb = p.GetBoundingBox()
            x0, y0 = TOMM(bb.GetLeft()), TOMM(bb.GetTop())
            x1, y1 = TOMM(bb.GetRight()), TOMM(bb.GetBottom())
            m = CLR + TRK / 2
            if p.GetAttribute() == pcbnew.PAD_ATTRIB_NPTH:
                m = 0.25 + TRK / 2            # hole clearance
            for c in _cells(x0 - m, y0 - m, x1 + m, y1 + m):
                cur = trk[c]
                if cur == -1: trk[c] = ni
                elif cur != ni: trk[c] = -2
            m = CLR + VIA_W / 2 + 0.05
            for c in _cells(x0 - m, y0 - m, x1 + m, y1 + m): via[c] = -2
    e = int(EDGE / GRID) + 1
    for ix in range(NX):
        for iy in range(NY):
            if ix < e or iy < e or ix >= NX - e or iy >= NY - e:
                c = ix * NY + iy
                if trk[c] == -1: trk[c] = -2
                via[c] = -2
    return trk, via

def new_used():
    return [[-1] * N, [-1] * N]

def astar(owner, used, ni, start, goal, window=None):
    """start, goal: (ix, iy, layer).  window: margin in cells round the two
    ends' bounding box, or None for the whole board."""
    trk, viag = owner
    sx, sy, sl = start; gx, gy, gl = goal
    if window is None:
        wx0, wy0, wx1, wy1 = 0, 0, NX - 1, NY - 1
    else:
        wx0 = max(0, min(sx, gx) - window); wx1 = min(NX - 1, max(sx, gx) + window)
        wy0 = max(0, min(sy, gy) - window); wy1 = min(NY - 1, max(sy, gy) + window)
    u0, u1 = used
    sc = sx * NY + sy; gc_ = gx * NY + gy
    def ok(c, l):
        o = trk[c]
        if o != -1 and o != ni: return False
        u = (u0 if l == 0 else u1)[c]
        return u == -1 or u == ni or c == sc or c == gc_
    LN = N
    s = sl * LN + sc; g_ = gl * LN + gc_
    def h(x, y, l):
        return abs(x - gx) + abs(y - gy) + (VIA_COST if l != gl else 0)
    openq = [(h(sx, sy, sl), 0, s)]
    came = {}; gs = {s: 0}
    while openq:
        f, gcost, cur = heapq.heappop(openq)
        if cur == g_:
            path = [cur]
            while path[-1] in came: path.append(came[path[-1]])
            out = []
            for st in reversed(path):
                l, c = divmod(st, LN); out.append((c // NY, c % NY, l))
            return out
        if gcost > gs.get(cur, 1 << 60): continue
        l, c = divmod(cur, LN); x, y = divmod(c, NY)
        nb = []
        if x + 1 <= wx1: nb.append((x + 1, y, c + NY))
        if x - 1 >= wx0: nb.append((x - 1, y, c - NY))
        if y + 1 <= wy1: nb.append((x, y + 1, c + 1))
        if y - 1 >= wy0: nb.append((x, y - 1, c - 1))
        for nx, ny, nc in nb:
            if not ok(nc, l): continue
            ng = gcost + 1; st = l * LN + nc
            if ng < gs.get(st, 1 << 60):
                gs[st] = ng; came[st] = cur
                heapq.heappush(openq, (ng + h(nx, ny, l), ng, st))
        if viag[c] != -2:
            ol = 1 - l
            if ok(c, ol):
                ng = gcost + VIA_COST; st = ol * LN + c
                if ng < gs.get(st, 1 << 60):
                    gs[st] = ng; came[st] = cur
                    heapq.heappush(openq, (ng + h(x, y, ol), ng, st))
    return None

def _stamp(used, x, y, l, m, ni):
    u = used[l]
    for dx in range(-m, m + 1):
        xx = x + dx
        if not 0 <= xx < NX: continue
        base = xx * NY
        for dy in range(-m, m + 1):
            yy = y + dy
            if 0 <= yy < NY and u[base + yy] == -1:
                u[base + yy] = ni

def mark(used, path, ni):
    for i, (x, y, l) in enumerate(path):
        _stamp(used, x, y, l, 2, ni)
        if i + 1 < len(path) and path[i + 1][2] != l:
            for ll in (0, 1): _stamp(used, x, y, ll, 3, ni)

LAY = [pcbnew.F_Cu, pcbnew.B_Cu]

def emit(b, path, net, width=TRK):
    runs = []; cur = [path[0]]
    for p in path[1:]:
        if p[2] != cur[-1][2]: runs.append(cur); cur = [p]
        else: cur.append(p)
    runs.append(cur)
    n = 0
    for i, run in enumerate(runs):
        simp = [run[0]]
        for p in run[1:]:
            if len(simp) >= 2:
                a, c = simp[-2], simp[-1]
                if (a[0] == c[0] == p[0]) or (a[1] == c[1] == p[1]):
                    simp[-1] = p; continue
            simp.append(p)
        for a, c in zip(simp, simp[1:]):
            track(b, a[0] * GRID, a[1] * GRID, c[0] * GRID, c[1] * GRID, a[2], net, width); n += 1
        if i < len(runs) - 1:
            p = runs[i][-1]
            v = pcbnew.PCB_VIA(b)
            v.SetPosition(pcbnew.VECTOR2I(MM(p[0] * GRID), MM(p[1] * GRID)))
            v.SetDrill(MM(VIA_D)); v.SetWidth(MM(VIA_W)); v.SetNet(net); b.Add(v)
    return n

def track(b, x0, y0, x1, y1, layer, net, width=TRK):
    t = pcbnew.PCB_TRACK(b)
    t.SetStart(pcbnew.VECTOR2I(MM(x0), MM(y0))); t.SetEnd(pcbnew.VECTOR2I(MM(x1), MM(y1)))
    t.SetWidth(MM(width)); t.SetLayer(LAY[layer]); t.SetNet(net); b.Add(t)

def fixed(b, used, pts, layer, net, ni, width=TRK):
    """A track laid by hand (the matrix's regular parts): drawn, and stamped
    into `used` so the router keeps clear of it."""
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        track(b, x0, y0, x1, y1, layer, net, width)
        L = max(abs(x1 - x0), abs(y1 - y0)); n = max(1, int(L / (GRID / 2)))
        for k in range(n + 1):
            x = x0 + (x1 - x0) * k / n; y = y0 + (y1 - y0) * k / n
            _stamp(used, int(round(x / GRID)), int(round(y / GRID)), layer, 2, ni)

def cell(x, y):
    return int(round(x / GRID)), int(round(y / GRID))
