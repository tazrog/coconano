import sys, zlib, struct
def conv(src, dst, scale=2):
    d = open(src, 'rb').read(); i = d.index(b'255\n') + 4; px = d[i:]
    w, h = 320, 240
    rows = []
    for y in range(h):
        r = px[y * w * 3:(y + 1) * w * 3]
        r = b''.join(r[x * 3:x * 3 + 3] * scale for x in range(w))
        rows += [r] * scale
    raw = b''.join(b'\0' + r for r in rows)
    def ch(t, x): return struct.pack('>I', len(x)) + t + x + struct.pack('>I', zlib.crc32(t + x) & 0xffffffff)
    open(dst, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w * scale, h * scale, 8, 2, 0, 0, 0))
                          + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b''))
if __name__ == '__main__':
    conv(sys.argv[1], sys.argv[2])
