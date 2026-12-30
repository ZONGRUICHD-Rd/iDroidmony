#!/usr/bin/env python3
"""initrd.py OUT INIT: the first file system of the machine: /init and three empty folders, the same bytes each time."""
import gzip, sys
o = bytearray(); files = [('.', 0o40755, b''), ('dev', 0o40755, b''), ('init', 0o100755, open(sys.argv[2], 'rb').read()), ('proc', 0o40755, b''), ('sys', 0o40755, b''), ('TRAILER!!!', 0, b'')]
for i, (n, m, d) in enumerate(files, 1):
    b = n.encode() + b'\0'; o += ('070701' + ''.join('%08X' % v for v in (i if m else 0, m, 0, 0, 2 if m & 0o40000 else 1, 0, len(d), 0, 0, 0, 0, len(b), 0))).encode() + b
    o += bytes(-len(o) % 4); o += d; o += bytes(-len(o) % 4)
o += bytes(-len(o) % 512); open(sys.argv[1], 'wb').write(gzip.compress(bytes(o), 9, mtime=0)); print(sys.argv[1], len(o), 'bytes unpacked')
