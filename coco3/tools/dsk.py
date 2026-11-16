"""dsk.py -- RS-DOS disk images (.dsk) and cassette images (.cas), for the
games' and the test disks' build scripts (it was the game engine's cge/disk.py).

A .dsk is 35 tracks of 18 sectors of 256 bytes, as Disk Extended Color
BASIC writes them: the FAT in track 17 sector 2, the directory in sectors
3-11.  A .cas is the CoCo's tape format, bytes as they come off the tape:
a leader of $55s, then blocks of $55 $3C, type, length, data, checksum,
$55."""

TRACKS, SECS = 35, 18


def blank():
    return bytearray(b'\xff' * (TRACKS * SECS * 256))


def _off(t, s):
    return (t * SECS + s - 1) * 256


def _gran(g):
    t = g // 2
    return t + (t >= 17), 1 + 9 * (g & 1)


def put(d, name, ext, data, ftype, ascii_):
    """name.ext into the first free directory entry and granules.  ftype 0
    a BASIC program, 2 machine code; ascii_ for a text file."""
    name, ext = name.upper()[:8], ext.upper()[:3]
    fat = d[_off(17, 2):_off(17, 2) + 68]
    free = [g for g in range(68) if fat[g] == 0xFF]
    nsec = max(1, -(-len(data) // 256))
    ngran = -(-nsec // 9)
    if ngran > len(free):
        raise IOError('the disk is full')
    chain = free[:ngran]
    for i, g in enumerate(chain):
        t, s0 = _gran(g)
        part = data[i * 2304:(i + 1) * 2304]
        for k in range(0, len(part), 256):
            o = _off(t, s0 + k // 256)
            d[o:o + 256] = bytes(part[k:k + 256]).ljust(256, b'\0')
        d[_off(17, 2) + g] = chain[i + 1] if i + 1 < ngran else 0xC0 + (nsec - 9 * (ngran - 1))
    last = len(data) - 256 * (nsec - 1) if data else 0
    for s in range(3, 12):
        for o in range(_off(17, s), _off(17, s) + 256, 32):
            if d[o] in (0, 0xFF):
                d[o:o + 32] = (name.ljust(8).encode() + ext.ljust(3).encode() +
                               bytes([ftype, 0xFF if ascii_ else 0, chain[0]]) +
                               last.to_bytes(2, 'big') + bytes(16))
                return
    raise IOError('the directory is full')


def files(d):
    """The directory: [(name, ext, type, bytes)]."""
    out = []
    fat = d[_off(17, 2):_off(17, 2) + 68]
    for s in range(3, 12):
        for o in range(_off(17, s), _off(17, s) + 256, 32):
            if d[o] == 0xFF:
                return out
            if d[o] == 0:
                continue
            e = d[o:o + 32]
            g, n = e[13], 0
            while fat[g] < 0xC0:
                n += 9
                g = fat[g]
            n += fat[g] & 0x0F
            size = (n - 1) * 256 + int.from_bytes(e[14:16], 'big') if n else 0
            out.append((e[:8].decode().rstrip(), e[8:11].decode().rstrip(), e[11], size))
    return out


def _entries(d):
    for s in range(3, 12):
        for o in range(_off(17, s), _off(17, s) + 256, 32):
            if d[o] == 0xFF:
                return
            if d[o] == 0:
                continue
            yield o, d[o:o + 8].decode('latin-1').rstrip(), d[o + 8:o + 11].decode('latin-1').rstrip()


def read(d, name, ext):
    """name.ext's bytes (KeyError if it is not there)"""
    fat = d[_off(17, 2):_off(17, 2) + 68]
    for o, n, e in _entries(d):
        if (n, e) == (name.upper(), ext.upper()):
            g, out = d[o + 13], bytearray()
            last = int.from_bytes(d[o + 14:o + 16], 'big')
            while fat[g] < 0xC0:
                t, s0 = _gran(g)
                out += d[_off(t, s0):_off(t, s0) + 9 * 256]
                g = fat[g]
            t, s0 = _gran(g)
            ns = fat[g] & 0x0F
            out += d[_off(t, s0):_off(t, s0) + ns * 256]
            return bytes(out[:len(out) - 256 + last]) if ns else bytes(out)
    raise KeyError(name + '.' + ext)


def delete(d, name, ext):
    """name.ext taken off: its granules freed, its entry emptied"""
    for o, n, e in _entries(d):
        if (n, e) == (name.upper(), ext.upper()):
            g = d[o + 13]
            while True:
                nxt = d[_off(17, 2) + g]
                d[_off(17, 2) + g] = 0xFF
                if nxt >= 0xC0:
                    break
                g = nxt
            d[o] = 0
            return
    raise KeyError(name + '.' + ext)


def decb_blocks(binfile):
    """A LOADM file's blocks: ([(address, bytes)], exec address)."""
    out, i = [], 0
    while i < len(binfile):
        if binfile[i] == 0:
            n = int.from_bytes(binfile[i + 1:i + 3], 'big')
            a = int.from_bytes(binfile[i + 3:i + 5], 'big')
            out.append((a, binfile[i + 5:i + 5 + n]))
            i += 5 + n
        elif binfile[i] == 0xFF:
            return out, int.from_bytes(binfile[i + 3:i + 5], 'big')
        else:
            raise ValueError('not a LOADM file')
    raise ValueError('a LOADM file without its end')


def cas(name, binfile):
    """A tape image CLOADM reads: one machine-code file, loaded and run where
    the LOADM file says (its blocks must be one run of memory)."""
    blocks, exe = decb_blocks(binfile)
    start = blocks[0][0]
    image = bytearray()
    for a, b in blocks:
        if a != start + len(image):
            gap = a - (start + len(image))
            if gap < 0:
                raise ValueError('overlapping blocks')
            image += bytes(gap)
        image += b
    out = bytearray()

    def block(btype, data):
        body = bytes([btype, len(data)]) + bytes(data)
        out.extend(b'\x55\x3C' + body + bytes([sum(body) & 0xFF]) + b'\x55')

    leader = b'\x55' * 128
    out += leader
    head = name.upper()[:8].ljust(8).encode() + bytes([2, 0, 0]) + exe.to_bytes(2, 'big') + start.to_bytes(2, 'big')
    block(0, head)
    out += leader
    for k in range(0, len(image), 255):
        block(1, image[k:k + 255])
    block(0xFF, b'')
    return bytes(out)
