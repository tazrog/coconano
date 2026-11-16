"""dungeon.py -- the layout of each of THE HOLLOW KING's levels.

A level is a grid of up to 10 x 7 rooms (the map shows it at three columns
and two lines a room).  generate() grows a tree of rooms from the entry,
puts the boss and the stair down at the far end of the longest branch (the
stair a dead end behind the boss, so the boss guards it), a locked vault at
the end of another branch, a hidden room off the side of another, adds a few
loops so the level is not just a tree, then deals out the special rooms,
the lairs, the chests and the traps, and each ordinary room's name and three
sentences from the level's banks.  The seed is the level's number, so a
level is the same every build.
"""
import random

W, H = 10, 7
DIRS = {'N': (0, -1), 'S': (0, 1), 'E': (1, 0), 'W': (-1, 0)}
OPP = {'N': 'S', 'S': 'N', 'E': 'W', 'W': 'E', 'U': 'D', 'D': 'U'}


class Room:
    def __init__(self, x, y):
        self.x, self.y = x, y
        self.exits = {}           # dir -> room index
        self.locked = set()       # dirs locked (the vault's door)
        self.secret = set()       # dirs hidden until found
        self.special = None       # the special room dict, if any
        self.monster = None       # (monster name, count) of a lair
        self.chest = False
        self.trapped = False      # a chest's trap
        self.trap = 0             # a room trap: 0 none, 1-4 its kind
        self.items = []           # item specs lying here
        self.name = None
        self.sent = None          # (a, b, c) sentence indices
        self.gate = None          # (flag, message, key) on the way in
        self.dist = 0
        self.up = self.down = False


def generate(L, monsters, rng_seed=None):
    rng = random.Random(1000 + L['num'] if rng_seed is None else rng_seed)
    for attempt in range(500):
        rooms = _try(L, monsters, rng)
        if rooms:
            return rooms
    raise RuntimeError('level %d: no layout fits' % L['num'])


def _try(L, monsters, rng):
    size = L['size']
    specials = L['specials']
    by_role = {}
    for s in specials:
        by_role.setdefault(s['role'], []).append(s)
    has_stairs = not any(s.get('nostair') for s in by_role.get('stairs', []))
    # ---- grow the tree
    sx, sy = rng.choice([(rng.randrange(W), 0), (rng.randrange(W), H - 1), (0, rng.randrange(H)), (W - 1, rng.randrange(H))])
    cells = {(sx, sy): 0}
    order = [(sx, sy)]
    parent = {(sx, sy): None}
    while len(order) < size:
        # grow from a random room, favouring the newer ones (long winding passages)
        k = len(order) - 1 - int(abs(rng.gauss(0, len(order) / 3)))
        k = max(0, min(len(order) - 1, k))
        cx, cy = order[k]
        opts = []
        for d, (dx, dy) in DIRS.items():
            nx, ny = cx + dx, cy + dy
            if 0 <= nx < W and 0 <= ny < H and (nx, ny) not in cells:
                opts.append((nx, ny))
        if not opts:
            continue
        n = rng.choice(opts)
        cells[n] = len(order)
        order.append(n)
        parent[n] = (cx, cy)
    rooms = [Room(x, y) for x, y in order]
    idx = {c: i for i, c in enumerate(order)}

    def link(a, b):
        ax, ay = rooms[a].x, rooms[a].y
        bx, by = rooms[b].x, rooms[b].y
        for d, (dx, dy) in DIRS.items():
            if (ax + dx, ay + dy) == (bx, by):
                rooms[a].exits[d] = b
                rooms[b].exits[OPP[d]] = a
                return d
        raise ValueError('not adjacent')

    for c, p in parent.items():
        if p is not None:
            link(idx[p], idx[c])
    # ---- distances from the entry, the tree's children
    children = {i: [] for i in range(len(rooms))}
    for c, p in parent.items():
        if p is not None:
            children[idx[p]].append(idx[c])
    dist = {0: 0}
    stack = [0]
    while stack:
        a = stack.pop()
        for b in children[a]:
            dist[b] = dist[a] + 1
            stack.append(b)
    leaves = [i for i in range(1, len(rooms)) if not children[i]]
    if len(leaves) < 6:
        return None
    # ---- the stair down: the farthest dead end; the boss its parent
    leaves.sort(key=lambda i: -dist[i])
    if has_stairs:
        stairs = leaves[0]
        boss = idx[parent[order[stairs]]]
        if boss == 0 or len(children[boss]) != 1 or dist[boss] < 6:
            return None
        bosszone = {boss, stairs}
    else:
        stairs = None
        boss = leaves[0]
        if dist[boss] < 6:
            return None
        bosszone = {boss}
    # the boss's own branch (everything past it) is off limits to the rest
    def subtree(a):
        out, st = set(), [a]
        while st:
            x = st.pop()
            out.add(x)
            st.extend(children[x])
        return out
    bosszone |= subtree(boss)
    # ---- the vault: another far dead end, not next to the entry or the boss
    cand = [i for i in leaves if i not in bosszone and dist[i] >= 3 and idx[parent[order[i]]] not in bosszone
            and idx[parent[order[i]]] != 0]
    if not cand:
        return None
    vault = rng.choice(cand[:max(1, len(cand) // 2)])
    vp = idx[parent[order[vault]]]
    for d, b in rooms[vp].exits.items():
        if b == vault:
            rooms[vp].locked.add(d)
            rooms[vault].locked.add(OPP[d])
    # ---- the hidden room: a new cell beside a room (the special with secret=True if any)
    secret = None
    if 'secret' in by_role:
        host_special = [s for s in specials if s.get('secret')]
        free = []
        for i, r in enumerate(rooms):
            if i in bosszone or i == vault or i == 0:
                continue
            for d, (dx, dy) in DIRS.items():
                nx, ny = r.x + dx, r.y + dy
                if 0 <= nx < W and 0 <= ny < H and (nx, ny) not in cells:
                    free.append((i, d, nx, ny))
        if not free:
            return None
        host, d, nx, ny = rng.choice(free)
        rooms.append(Room(nx, ny))
        secret = len(rooms) - 1
        cells[(nx, ny)] = secret
        rooms[host].exits[d] = secret
        rooms[secret].exits[OPP[d]] = host
        rooms[host].secret.add(d)
        rooms[secret].secret.add(OPP[d])
        dist[secret] = dist[host] + 1
        secret_host = host
    else:
        secret_host = None
    # ---- loops: a few extra doors between neighbours, away from the special places
    fixed = bosszone | {vault, 0} | ({secret} if secret is not None else set())
    extra = 0
    for _ in range(200):
        if extra >= max(3, len(rooms) // 7):
            break
        a = rng.randrange(len(rooms))
        if a in fixed:
            continue
        d = rng.choice(list(DIRS))
        dx, dy = DIRS[d]
        b = cells.get((rooms[a].x + dx, rooms[a].y + dy))
        if b is None or b in fixed or d in rooms[a].exits:
            continue
        rooms[a].exits[d] = b
        rooms[b].exits[OPP[d]] = a
        extra += 1
    # ---- the special rooms
    taken = set()

    def put(i, s):
        rooms[i].special = s
        taken.add(i)

    put(0, by_role['entry'][0])
    rooms[0].up = True
    if has_stairs:
        put(stairs, by_role['stairs'][0])
        rooms[stairs].down = True
    put(boss, by_role['boss'][0])
    put(vault, by_role['vault'][0])
    if secret is not None:
        put(secret, by_role['secret'][0])
    maxd = max(dist[i] for i in range(len(rooms)))
    free_rooms = [i for i in range(len(rooms)) if i not in taken and i not in bosszone]
    hosts = [s for s in specials if s.get('secret')]
    for s in hosts:                       # the room the hidden door is in
        if secret_host in taken or secret_host in bosszone:
            return None
        put(secret_host, s)
        free_rooms.remove(secret_host)
    for role in ('near', 'far', 'any'):
        for s in by_role.get(role, []):
            if s.get('secret'):
                continue
            if role == 'near':
                c = [i for i in free_rooms if 1 <= dist[i] <= 4]
            elif role == 'far':
                c = [i for i in free_rooms if dist[i] >= maxd // 2]
            else:
                c = free_rooms[:]
            if not c:
                return None
            i = rng.choice(c)
            put(i, s)
            free_rooms.remove(i)
    # ---- the boss gate (the way in to the boss)
    bs = rooms[boss].special
    if bs.get('gate'):
        rooms[boss].gate = (bs['gate'], bs.get('gatemsg', 'The way is barred.'), L.get('key') if bs['gate'] == 'LASTSEAL' else None)
    # ---- lairs, chests, traps among the ordinary rooms
    plain = [i for i in free_rooms]
    rng.shuffle(plain)
    near_entry = [i for i in plain if dist[i] <= 1]
    plain = [i for i in plain if dist[i] > 1] + near_entry
    if len(plain) < L['lairs'] + L['chests']:
        return None
    lv_monsters = [m for m in monsters if m['tier'] == L['num'] and not m['boss'] and not m['mirror']]
    for i in plain[:L['lairs']]:
        m = rng.choice(lv_monsters)
        lo, hi = m['group']
        rooms[i].monster = (m['name'], rng.randint(lo, hi))
    rest = plain[L['lairs']:]
    for i in rest[:L['chests']]:
        rooms[i].chest = True
        rooms[i].trapped = rng.randint(1, 3) == 1
    rest = rest[L['chests']:]
    for i in rest[:L['traps']]:
        rooms[i].trap = rng.randint(1, 4)
    # specials' own monsters
    for i, r in enumerate(rooms):
        s = r.special
        if s and s.get('monster'):
            r.monster = (s['monster'], s.get('count', 1))
        if s and s.get('items'):
            r.items = list(s['items'])
    # the level's key, if no special room or hook hands it out: in a lair
    key = L.get('key')
    if key and not _gives(L, key):
        lairs = [i for i in plain[:L['lairs']] if dist[i] >= 2]
        if not lairs:
            return None
        rooms[rng.choice(lairs)].items.append((key,))
    # ---- names and sentences for the ordinary rooms
    names = L['names'][:]
    rng.shuffle(names)
    bank = [list(range(len(L[k]))) for k in ('a', 'b', 'c')]
    for b in bank:
        rng.shuffle(b)
    pos = [0, 0, 0]
    used = set()
    k = 0
    for i, r in enumerate(rooms):
        for d in range(len(r.exits)):
            pass
        r.dist = dist.get(i, 0)
        if r.special:
            continue
        r.name = names[k % len(names)]
        k += 1
        for _ in range(50):
            t = tuple(bank[j][(pos[j] + _ * (j + 1)) % len(bank[j])] for j in range(3))
            if t not in used:
                break
        used.add(t)
        for j in range(3):
            pos[j] += 1
        r.sent = t
    return rooms


def _gives(L, key):
    """does any special room hold, or any hook give, this item"""
    def walk(ops):
        for op in ops:
            if op[0] == 'give' and op[1] == key:
                return True
            for a in op[1:]:
                if isinstance(a, list) and walk(a):
                    return True
        return False
    for s in L['specials']:
        if any(it[0] == key for it in s.get('items', [])):
            return True
        for ops in s.get('hooks', {}).values():
            if walk(ops):
                return True
    return False


def draw(rooms):
    """the level as text (for checking by eye)"""
    g = [[' '] * (W * 3) for _ in range(H * 2)]
    for i, r in enumerate(rooms):
        ch = '#'
        if r.special:
            ch = {'entry': '<', 'stairs': '>', 'boss': 'B', 'vault': 'V', 'secret': '?'}.get(r.special['role'], '*')
        elif r.monster:
            ch = 'M'
        elif r.chest:
            ch = '$'
        elif r.trap:
            ch = 'T'
        g[r.y * 2][r.x * 3] = ch
        if 'E' in r.exits:
            g[r.y * 2][r.x * 3 + 1] = '+' if 'E' in r.locked else '.' if 'E' in r.secret else '-'
            g[r.y * 2][r.x * 3 + 2] = '+' if 'E' in r.locked else '.' if 'E' in r.secret else '-'
        if 'S' in r.exits:
            g[r.y * 2 + 1][r.x * 3] = '+' if 'S' in r.locked else '.' if 'S' in r.secret else '|'
    return '\n'.join(''.join(row).rstrip() for row in g)


if __name__ == '__main__':
    import rules
    import levels_a, levels_b
    for L in (levels_a.L1, levels_a.L2, levels_a.L3, levels_a.L4, levels_a.L5,
              levels_b.L6, levels_b.L7, levels_b.L8, levels_b.L9, levels_b.L10):
        rooms = generate(L, rules.MONSTERS)
        print('Level %d: %d rooms' % (L['num'], len(rooms)))
        print(draw(rooms))
        print()
