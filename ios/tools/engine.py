#!/usr/bin/env python3
"""engine.py IPA OUT [NAME...]: takes QEMU out of a release of UTM (https://github.com/utmapp/UTM): the emulator of an aarch64 machine (or the frameworks NAME...) and the libraries it is linked to, nothing else, as frameworks in OUT.
Also OUT/qemu.txt: what was taken."""
import os, shutil, struct, sys, zipfile

def libraries(b):
    """The names of the libraries in a Mach-O file's load commands."""
    if struct.unpack_from('<I', b)[0] != 0xfeedfacf: raise SystemExit('not a 64-bit Mach-O file')
    n = struct.unpack_from('<I', b, 16)[0]; at = 32; names = []
    for _ in range(n):
        cmd, size = struct.unpack_from('<II', b, at)
        if cmd & 0x7fffffff in (0xc, 0x18, 0x1f, 0x20): o = struct.unpack_from('<I', b, at + 8)[0]; names.append((cmd, b[at + o:at + size].split(b'\0')[0].decode()))
        at += size
    return names

want = sys.argv[3:] or ['qemu-aarch64-softmmu']; z = zipfile.ZipFile(sys.argv[1]); out = sys.argv[2]; names = z.namelist(); top = next(n.split('/Frameworks/')[0] for n in names if f'/Frameworks/{want[0]}.framework/' in n) + '/Frameworks/'
shutil.rmtree(out, ignore_errors=True); os.makedirs(out); todo = [f'{w}.framework/{w}' for w in want]; have = []
while todo:
    f = todo.pop(0)
    if f in have: continue
    if top + f not in names: raise SystemExit('missing: ' + f)
    have.append(f); todo += [l[7:] for _, l in libraries(z.read(top + f)) if l.startswith('@rpath/') and '.framework/' in l]
for f in have:
    d = f.split('/')[0]
    for n in names:
        if n.startswith(top + d + '/') and not n.endswith('/') and '_CodeSignature' not in n: p = os.path.join(out, n[len(top):]); os.makedirs(os.path.dirname(p), exist_ok=True); open(p, 'wb').write(z.read(n)); os.chmod(p, 0o755 if n == top + f else 0o644)
open(os.path.join(out, 'qemu.txt'), 'w').write('\n'.join(sorted(f.split('.framework')[0] for f in have)) + '\n'); print(len(have), 'frameworks,', sum(os.path.getsize(os.path.join(out, f)) for f in have) // 1000000, 'MB')
