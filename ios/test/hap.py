#!/usr/bin/env python3
"""hap.py: makes a small HAP, has it signed (hap.swift) and looks at every part of the outcome. hap.py make OUT | hap.py check FILE KEYS (needs openssl)"""
import hashlib, os, struct, subprocess, sys, zipfile, zlib
def make(o):
    os.environ.setdefault('PYTHONHASHSEED', '0'); z = zipfile.ZipFile(o, 'w')
    def put(n, d, m): i = zipfile.ZipInfo(n, (2026, 1, 2, 3, 4, 6)); i.compress_type = m; z.writestr(i, d)
    put('module.json', b'{"app":{"bundleName":"com.example.tried"},"module":{"requestPermissions":[{"name":"ohos.permission.INTERNET"},{"name":"ohos.permission.CAMERA"}]}}', zipfile.ZIP_DEFLATED)
    put('ets/modules.abc', bytes(range(256)) * 77, zipfile.ZIP_STORED); put('libs/arm64-v8a/liba.so', b'\x7fELF' + bytes(i * 7 & 255 for i in range(1300000)), zipfile.ZIP_STORED); put('libs/arm64-v8a/libb.so', b'\x7fELF' + b'xy' * 1000, zipfile.ZIP_DEFLATED)
    put('resources.index', b'index' * 99, zipfile.ZIP_STORED); put('resources/base/media/a.png', bytes(i * i & 255 for i in range(300001)), zipfile.ZIP_DEFLATED); z.close()
H = lambda *b: hashlib.sha256(b''.join(b)).digest()
def cms(sig, keys, content=None):
    open('t.sig', 'wb').write(sig); a = ['openssl', 'cms', '-verify', '-inform', 'DER', '-in', 't.sig', '-CAfile', 't.pem', '-purpose', 'any', '-binary', '-out', 't.out']
    if content is not None: open('t.in', 'wb').write(content); a += ['-content', 't.in']
    r = subprocess.run(a, capture_output=True, text=True); assert r.returncode == 0, r.stderr; return open('t.out', 'rb').read()
def tree(d):
    if len(d) <= 4096: return b'', H(d.ljust(4096, b'\0'))
    lv = []; x = d
    while True:
        x = b''.join(H(x[i:i + 4096].ljust(4096, b'\0')) for i in range(0, len(x), 4096)); x += bytes(-len(x) % 4096); lv.append(x)
        if len(x) == 4096: return b''.join(reversed(lv)), H(x)
def sealed(b, keys, data, at):
    zero, n, flags, size = struct.unpack_from('<IIIQ', b); inside, ext = struct.unpack_from('<II', b, 52); assert size == len(data) and inside == flags == (1 if at else 0); t, top = tree(data)
    about = struct.pack('<BBBBIQ64s32xIIQ', 1, 1, 12, 0, 0, size, top, inside, 0, at).ljust(256, b'\0'); cms(b[60:60 + n], keys, b'FSVerity' + struct.pack('<HH', 1, 32) + H(about))
    if at: k, l, ts, ta = struct.unpack_from('<IIQQ', b, ext); assert (k, l, ts, ta) == (1, 80, len(t), at) and b[ext + 24:ext + 88] == top.ljust(64, b'\0')
    return t
def check(f, keys):
    subprocess.run(['openssl', 'x509', '-inform', 'DER', '-in', keys + '/root.der', '-out', 't.pem'], check=True); d = open(f, 'rb').read(); z = zipfile.ZipFile(f); assert z.testzip() is None
    e = d.rindex(b'PK\5\6'); cd, = struct.unpack_from('<I', d, e + 16); assert d[cd - 20:cd - 4] == b'<hap sign block>' and struct.unpack_from('<I', d, cd - 4)[0] == 3; count, size = struct.unpack_from('<IQ', d, cd - 32); at = cd - size; block = d[at:cd]
    parts = {}; [parts.__setitem__(t, block[o:o + n]) for t, n, o in (struct.unpack_from('<III', block, 12 * i) for i in range(count))]; assert set(parts) == {0x20000000, 0x20000002, 0x20000003}
    prop, prof, sig = parts[0x20000003], parts[0x20000002], parts[0x20000000]; end = bytearray(d[e:]); struct.pack_into('<I', end, 16, at); sums = []
    for x in (d[:at], d[cd:e], bytes(end)): sums += [H(b'\xa5', struct.pack('<I', len(x[i:i + (1 << 20)])), x[i:i + (1 << 20)]) for i in range(0, len(x), 1 << 20)]
    c = cms(sig, keys); assert c == struct.pack('<5I', 2, 1, 40, 0x201, 32) + H(b'\x5a', struct.pack('<I', len(sums)), b''.join(sums), prop, prof), 'the sum of all'; import json; p = json.loads(cms(prof, keys)); print(p['bundle-info']['bundle-name'], p['bundle-info']['app-identifier'], p['acls'], p['uuid'])
    t, n, o = struct.unpack_from('<III', prop); assert t == 0x30000001 and o == at + 48 and d[o:o + n] == prop[12:]; c = prop[12:]; m, v, all_, k, fl = struct.unpack_from('<QIIII', c); assert m == 0xe046c8c65389fccd and all_ == len(c) and k == 3 and fl == 3; seg = [struct.unpack_from('<III', c, 32 + 12 * i) for i in range(3)]
    assert struct.unpack_from('<IBBB', c, seg[0][1]) == (0x1e3831ab, 1, 1, 12); stored = [i for i in z.infolist() if i.compress_type == 0 and (i.filename.startswith('libs/') or i.filename.endswith('.abc'))]; first = min((i for i in z.infolist() if i not in stored), key=lambda i: i.header_offset)
    def body(i): return i.header_offset + 30 + sum(struct.unpack_from('<HH', d, i.header_offset + 26))
    for i in stored + [first]: assert body(i) % 4096 == 0, i.filename
    run = body(first); w = c[seg[1][1]:seg[1][1] + seg[1][2]]; assert struct.unpack_from('<I', w)[0] == 0xc1b5cc66; tl = len(tree(d[:run])[0]); ta = o + seg[0][1] - tl; assert ta % 4096 == 0; t = sealed(w[4:], keys, d[:run], ta); assert d[ta:ta + tl] == t, 'the tree'
    n = c[seg[2][1]:seg[2][1] + seg[2][2]]; mg, ln, k = struct.unpack_from('<III', n); assert mg == 0x0ed2e720 and ln == len(n)
    for i in range(k): a, al, b, bl = struct.unpack_from('<4I', n, 12 + 16 * i); name = n[a:a + al].decode(); sealed(n[b:b + bl], keys, z.read(name), 0); print('sealed', name)
    print('good:', len(d), 'bytes, code up to', run, end='\n')
make(sys.argv[2]) if sys.argv[1] == 'make' else check(sys.argv[2], sys.argv[3])
