#!/usr/bin/env python3
"""check.py IPA: is everything in it that the app needs, and nothing of a firmware?"""
import os, plistlib, re, struct, sys, zipfile
z = zipfile.ZipFile(sys.argv[1]); A = 'Payload/Droidmony.app/'; n = {i.filename: i.file_size for i in z.infolist()}; bad = z.testzip()
if bad: raise SystemExit('damaged: ' + bad)
for f in ['Droidmony', 'Info.plist', 'AppIcon60x60@2x.png', 'guest/kernel', 'guest/initrd', 'guest/guest.erofs', 'guest/data.sparse', 'guest/qemu/keymaps/en-us', 'Frameworks/qemu-aarch64-softmmu.framework/qemu-aarch64-softmmu', 'Frameworks/machine.framework/machine', 'Frameworks/slirp.0.framework/slirp.0', 'Frameworks/MoltenVK.framework/MoltenVK', 'Frameworks/vulkan_kosmickrisp.framework/vulkan_kosmickrisp']:
    if not n.get(A + f): raise SystemExit('missing: ' + f)
p = plistlib.loads(z.read(A + 'Info.plist')); assert p['CFBundleExecutable'] == 'Droidmony' and p['CFBundleIdentifier']
def libraries(b):
    assert struct.unpack_from('<I', b)[0] == 0xfeedfacf; at = 32; r = []; platform = None
    for _ in range(struct.unpack_from('<I', b, 16)[0]):
        c, s = struct.unpack_from('<II', b, at)
        if c & 0x7fffffff in (0xc, 0x18, 0x1f, 0x20): o = struct.unpack_from('<I', b, at + 8)[0]; r.append(b[at + o:at + s].split(b'\0')[0].decode())
        if c == 0x32: platform = struct.unpack_from('<I', b, at + 8)[0]
        at += s
    return platform, r
def exported(b): # what dlsym finds
    at = 32; r = set()
    for _ in range(struct.unpack_from('<I', b, 16)[0]):
        c, s = struct.unpack_from('<II', b, at)
        if c == 2:
            sy, k, st, _ = struct.unpack_from('<IIII', b, at + 8)
            for i in range(k):
                x, t = struct.unpack_from('<IB', b, sy + 16 * i)
                if t & 0xe0 == 0 and t & 0x11 == 1 and t & 0xe: e = b.index(b'\0', st + x); r.add(b[st + x:e].decode())
        at += s
    return r
want = re.findall(r'\bf\("(\w+)"\)', open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../App/Engine.swift'), encoding='utf-8').read()); have = exported(z.read(A + 'Frameworks/machine.framework/machine')); gone = [w for w in want if '_' + w not in have]
if len(want) < 5 or gone: raise SystemExit(f'the engine does not give the app what it asks for: {gone or want}')
for f in n:
    if f == A + 'Droidmony' or '.framework/' in f and f.split('/')[-1] == f.split('/')[-2][:-10]:
        plat, l = libraries(z.read(f)); assert plat == 2, f + ' is not for iPhones'
        for x in l:
            if x.startswith('@rpath/') and A + 'Frameworks/' + x[7:] not in n: raise SystemExit(f'{f} needs {x}')
if any(f.endswith('.img') for f in n): raise SystemExit('an image of a firmware?')
print('good:', p['CFBundleShortVersionString'], len(n), 'files,', sum(n.values()) // 1000000, 'MB unpacked')
