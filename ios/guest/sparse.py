#!/usr/bin/env python3
"""sparse.py FILE OUT: the parts of a file that are not zero, for the app (ios/App/Engine/Machine.swift): zlib("DMSP", version 1, length of the file, then for each part: where, how long, bytes)."""
import os, struct, sys, zlib
out = [b'DMSP' + struct.pack('<IQ', 1, os.path.getsize(sys.argv[1]))]; B = 4096; run = None
with open(sys.argv[1], 'rb') as f:
    fd = f.fileno(); end = os.path.getsize(sys.argv[1]); at = 0
    while at < end:
        try: at = os.lseek(fd, at, os.SEEK_DATA)
        except OSError: break
        hole = os.lseek(fd, at, os.SEEK_HOLE); at -= at % B
        while at < hole:
            b = os.pread(fd, B, at)
            if b.count(0) != len(b):
                if run and run[0] + len(run[1]) == at and len(run[1]) < 1 << 20: run[1] += b
                else:
                    if run: out.append(struct.pack('<QQ', run[0], len(run[1])) + bytes(run[1]))
                    run = [at, bytearray(b)]
            at += B
if run: out.append(struct.pack('<QQ', run[0], len(run[1])) + bytes(run[1]))
z = zlib.compressobj(9, zlib.DEFLATED, -15); open(sys.argv[2], 'wb').write(z.compress(b''.join(out)) + z.flush())
