#!/usr/bin/env python3
"""initrd.py OUT INIT [FILES]: the first file system of the machine: /init, three empty folders and, as /new, the tree FILES (ios/guest/files.sh); the same bytes each time."""
import gzip, os, sys
o = bytearray(); files = [('.', 0o40755, b''), ('dev', 0o40755, b''), ('init', 0o100755, open(sys.argv[2], 'rb').read())]
if len(sys.argv) > 3:
    files.append(('new', 0o40755, b''))
    for r, ds, fs in sorted(os.walk(sys.argv[3])):
        ds.sort(); at = 'new' + r[len(sys.argv[3]):].replace(os.sep, '/')
        if at != 'new': files.append((at, 0o40755, b''))
        for f in sorted(fs): files.append((at + '/' + f, 0o100755 if f == 'msh' or '/bin' in at or f.endswith('.so') else 0o100644, open(os.path.join(r, f), 'rb').read()))
files += [('proc', 0o40755, b''), ('sys', 0o40755, b''), ('TRAILER!!!', 0, b'')]
for i, (n, m, d) in enumerate(files, 1):
    b = n.encode() + b'\0'; o += ('070701' + ''.join('%08X' % v for v in (i if m else 0, m, 0, 0, 2 if m & 0o40000 else 1, 0, len(d), 0, 0, 0, 0, len(b), 0))).encode() + b
    o += bytes(-len(o) % 4); o += d; o += bytes(-len(o) % 4)
o += bytes(-len(o) % 512); open(sys.argv[1], 'wb').write(gzip.compress(bytes(o), 9, mtime=0)); print(sys.argv[1], len(o), 'bytes unpacked')
