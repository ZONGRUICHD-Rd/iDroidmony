# screen.py LISTS PICS [SHOTS [FACTOR]]: puts the lists of ios/test/screen.cc together as ios/guest/screen.cc does with the dots (nearest dot) and compares them with the pictures it has made without lists; or, with SHOTS (list-I.rgba, from
# ios/test/compose.swift, FACTOR times as large), what the phone's compositor makes of them with what should come out: between dots it goes smoothly. Needs numpy.
import os, struct, sys
import numpy as np
F = struct.Struct('<QQQIIIi4i4if4x')
def enc(v): return np.where(v <= .0031308, v * 12.92, 1.055 * np.power(np.maximum(v, 1e-9), 1 / 2.4) - .055)
def load(f):
    b = open(f, 'rb').read(); w, h, n, size = struct.unpack_from('<4I', b); assert size == F.size, (size, F.size); at = 16; l = []
    for _ in range(n):
        v = F.unpack_from(b, at); at += size; d = dict(at=v[0], size=v[1], key=v[2], row=v[3], fmt=v[4], flags=v[5], color=v[6] & 0xffffffff, dst=v[7:11], crop=v[11:15], alpha=v[15])
        if v[0]: d['px'] = b[at:at + v[1]]; at += v[1]
        l.append(d)
    return w, h, l
def dots(d):
    r, f = d['row'], d['fmt']; h = len(d['px']) // r; b = np.frombuffer(d['px'], 'u1').reshape(h, r)
    if f == 3: v = b.view('<u2').astype('u4'); return np.stack([(v >> 11) / 31, (v >> 5 & 63) / 63, (v & 31) / 31, np.ones(v.shape)], -1)
    if f == 34: v = b.view('<u4'); return np.stack([(v & 1023) / 1023, (v >> 10 & 1023) / 1023, (v >> 20 & 1023) / 1023, (v >> 30) / 3], -1)
    if f == 39: v = b.view('<f2').reshape(h, -1, 4).astype('f8').clip(0, 1); return np.concatenate([enc(v[..., :3]), v[..., 3:]], -1)
    return b.reshape(h, -1, 4) / 255
def smooth(p, u, v, crop):
    cx, cy, cw, ch = crop; u = u.clip(cx + .5, cx + cw - .5) - .5; v = v.clip(cy + .5, cy + ch - .5) - .5; x = np.floor(u).astype(int); y = np.floor(v).astype(int); fx = (u - x)[..., None]; fy = (v - y)[..., None]; g = lambda y, x: p[y.clip(0, p.shape[0] - 1), x.clip(0, p.shape[1] - 1)]
    return (g(y, x) * (1 - fx) + g(y, x + 1) * fx) * (1 - fy) + (g(y + 1, x) * (1 - fx) + g(y + 1, x + 1) * fx) * fy
def compose(w, h, l, big=0):
    if big: w *= big; h *= big
    o = np.zeros((h, w, 4)); o[..., 3] = 1
    for d in l:
        x, y, dw, dh = (v * max(big, 1) for v in d['dst']); ys, xs = np.mgrid[max(0, y):min(h, y + dh), max(0, x):min(w, x + dw)]
        if d['flags'] & 1: c = d['color']; a = (c >> 24) / 255; s = np.broadcast_to(np.array([(c & 255) / 255 * a, (c >> 8 & 255) / 255 * a, (c >> 16 & 255) / 255 * a, a]), ys.shape + (4,)).copy()
        else:
            p = dots(d); cx, cy, cw, ch = d['crop']; t = d['flags'] >> 2 & 3; a, b = xs - x, ys - y; u, v, uw, vh = [(a, b, dw, dh), (b, dw - 1 - a, dh, dw), (dw - 1 - a, dh - 1 - b, dw, dh), (dh - 1 - b, a, dh, dw)][t] # quarter turns clockwise
            s = smooth(p, cx + (u + .5) * cw / uw, cy + (v + .5) * ch / vh, d['crop']) if big else p[(cy + v * ch // vh).clip(0, p.shape[0] - 1), (cx + u * cw // uw).clip(0, p.shape[1] - 1)].copy()
        if d['flags'] & 2: s[..., 3] = 1
        s *= d['alpha']; q = o[ys[:, 0][:, None], xs[0][None]]; o[ys[:, 0][:, None], xs[0][None]] = s + q * (1 - s[..., 3:])
    return o
def main():
    lists, pics, shots = sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None; big = int(sys.argv[4]) if len(sys.argv) > 4 else 1; bad = 0; k = 0
    for i in range(1, 13):
        f = f'{lists}/list-{i}.bin'; 
        if not os.path.exists(f): continue
        w, h, l = load(f); k += 1
        if shots:
            a = np.frombuffer(open(f'{shots}/list-{i}.rgba', 'rb').read(), 'u1').reshape(h * big, w * big, 4)[..., :3].astype(int); e = abs(a - np.rint(compose(w, h, l, big)[..., :3] * 255).astype(int)).max(-1); far = (e > 6).mean() * 100; bad += far > 1.5 # half floats are smoothed before they are made what the panel wants, which is a little off here
            print(f'{i}: {len(l)} pictures, {big} times as large, the phone: mean {e.mean():.2f}, at most {e.max()}, {far:.2f}% differ by more than 6'); continue
        a = np.rint(compose(w, h, l)[..., :3] * 255).astype(int); name = 'the list'
        # the first picture without lists is an empty screen, and there one more was shown after the picture that is gone
        n = i + int(os.environ.get('SKIP', 1)) + (i > 9); p = f'{pics}/pic-{n}.bin'
        if not os.path.exists(p): continue
        b = open(p, 'rb').read(); assert struct.unpack_from('<2I', b) == (w, h); q = np.frombuffer(b, 'u1', offset=8).reshape(h, w, 4)[..., :3].astype(int); e = abs(a - q).max(-1); far = (e > 6).mean() * 100; bad += far > .6
        print(f'{i}: {len(l)} pictures, {name} against the dots: mean {e.mean():.2f}, at most {e.max()}, {far:.2f}% differ by more than 6')
    print('GOOD' if k and not bad else 'BAD'); return bad > 0 or not k
if __name__ == '__main__': sys.exit(main())
