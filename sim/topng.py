# topng.py in.ppm out.png
import sys, zlib, struct
d = open(sys.argv[1], 'rb').read()
w, h = map(int, d.split(b'\n')[1].split())
px = d[d.index(b'255\n') + 4:]
raw = b''.join(b'\0' + px[y * w * 3:(y + 1) * w * 3] for y in range(h))
def ch(t, b): return struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t + b))
open(sys.argv[2], 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
                              + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b''))
