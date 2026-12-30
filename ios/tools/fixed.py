#!/usr/bin/env python3
"""fixed.py OLD.ipa NEW.ipa VERSION: the released 0.2.2 with the one instruction changed that kept JIT from starting on iOS 26 and later, under another version number.

The engine asked for its memory as writable first; it has to be executable first (ios/engine/apple.c, dm_jit). Nothing is compiled: this very change was tried on an iPhone 18 Pro. The app also gets the icon of today (ios/App/icon.png), and the hashes of the ad-hoc signature are renewed."""
import hashlib, os, plistlib, struct, subprocess, sys, tempfile, zipfile
OLD, NEW, VERSION = sys.argv[1:]
if hashlib.sha256(open(OLD, 'rb').read()).hexdigest() != '6f661e253938264f0d902bb93773d95bff657efd4fbf1f3d886f00667fd10eed': raise SystemExit(OLD + ' is not the released 0.2.2')
z = zipfile.ZipFile(OLD); F = {i.filename: z.read(i) for i in z.infolist() if not i.is_dir()}
K = 'Frameworks/machine.framework/machine'; R = 'Payload/Droidmony.app/'; ENGINE, APP, SEAL, INFO = R + K, R + 'Droidmony', R + '_CodeSignature/CodeResources', R + 'Info.plist'

def directories(b):
    """the signature's code directories: where the hashes are, how many special ones and pages, the end of the code, the hash's size and kind, the page size"""
    at = 32; sig = None; r = []
    for _ in range(struct.unpack_from('<I', b, 16)[0]):
        c, l = struct.unpack_from('<II', b, at)
        if c == 0x1d: sig = struct.unpack_from('<I', b, at + 8)[0]
        at += l
    magic, _, n = struct.unpack_from('>III', b, sig); assert magic == 0xfade0cc0
    for i in range(n):
        o = sig + struct.unpack_from('>I', b, sig + 16 + 8 * i)[0]
        if struct.unpack_from('>I', b, o)[0] != 0xfade0c02: continue
        h, _, special, pages, end = struct.unpack_from('>5I', b, o + 16); size, kind, _, page = struct.unpack_from('4B', b, o + 36); r.append((o + h, special, pages, end, size, kind, 1 << page))
    return r
def digest(kind, size, d): return (hashlib.sha1 if kind == 1 else hashlib.sha256)(d).digest()[:size]
def pages(b, renew):
    wrong = 0
    for h, _, n, end, size, kind, page in directories(b):
        for i in range(n):
            w = digest(kind, size, bytes(b[i * page:min((i + 1) * page, end)])); q = h + i * size
            if b[q:q + size] != w:
                wrong += 1
                if renew: b[q:q + size] = w
    return wrong

def icon(n):
    """ios/App/icon.png, n pixels wide: with the Mac's own tool, elsewhere with Pillow"""
    src = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../App/icon.png')
    with tempfile.TemporaryDirectory() as d:
        to = os.path.join(d, 'i.png')
        if sys.platform == 'darwin': subprocess.run(['sips', '-z', str(n), str(n), src, '--out', to], check=True, stdout=subprocess.DEVNULL)
        else:
            from PIL import Image
            Image.open(src).resize((n, n), Image.LANCZOS).save(to)
        return open(to, 'rb').read()
ICONS = {n: icon(struct.unpack('>I', F[n][16:20])[0]) for n in F if n.startswith(R + 'AppIcon')}; assert len(ICONS) == 4

m = bytearray(F[ENGINE]); at = 0x9034
assert m[at:at + 4] == struct.pack('<I', 0x52800062) # mov w2, #3: PROT_READ | PROT_WRITE
m[at:at + 4] = struct.pack('<I', 0x528000a2); assert pages(m, True) and not pages(m, False) # mov w2, #5: PROT_READ | PROT_EXEC
s = plistlib.loads(F[SEAL]); assert s['files2'][K]['hash2'] == hashlib.sha256(F[ENGINE]).digest() and 'Info.plist' not in s['files2']
s['files'][K] = hashlib.sha1(m).digest(); s['files2'][K]['hash2'] = hashlib.sha256(m).digest(); 
for n, b in ICONS.items(): s['files'][n[len(R):]] = hashlib.sha1(b).digest(); s['files2'][n[len(R):]]['hash2'] = hashlib.sha256(b).digest()
seal = plistlib.dumps(s)
p = plistlib.loads(F[INFO]); p['CFBundleShortVersionString'] = VERSION; info = plistlib.dumps(p, fmt=plistlib.FMT_BINARY)
a = bytearray(F[APP])
for h, special, _, _, size, kind, _ in directories(a):
    for slot, was, now in (1, F[INFO], info), (3, F[SEAL], seal):
        q = h - slot * size; assert special >= slot and a[q:q + size] == digest(kind, size, was); a[q:q + size] = digest(kind, size, now)
assert not pages(a, False)
G = {**F, **ICONS}; G[ENGINE], G[SEAL], G[INFO], G[APP] = bytes(m), seal, info, bytes(a)
with zipfile.ZipFile(NEW, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as o:
    for i in z.infolist(): o.writestr(i, b'' if i.is_dir() else G[i.filename], zipfile.ZIP_DEFLATED, 6)
print(NEW, VERSION, 'changed:', *(n[len(R):] for n in F if F[n] != G[n]))
