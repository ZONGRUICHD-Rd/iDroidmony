"""firmware.py OUT: the partitions of the firmware the app offers, fetched and unpacked in one go."""
import hashlib, os, struct, subprocess, sys, zlib
U = 'https://update.dbankcdn.com/download/data/pub_13/HWHOTA_hota_900_9/6e/v3/v8JuxUb2TBejup8P2vgrrQ/full/update_full_base.zip'; AT = 3387982; SIZE = 8427264743; END = 7050120690
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
def pieces():
    P = 64 << 20; z = zlib.decompressobj(-15)
    import concurrent.futures as c
    def get(a):
        b = min(END, a + P)
        for _ in range(8):
            d = subprocess.run(['curl', '-sS', '-m', '180', '-r', f'{a}-{b - 1}', U], capture_output=True).stdout
            if len(d) == b - a: return d
        raise SystemExit('no more of the firmware at %d' % a)
    with c.ThreadPoolExecutor(8) as x:
        q = []; a = AT
        while a < END or q:
            while a < END and len(q) < 10: q.append(x.submit(get, a)); a += P
            yield z.decompress(q.pop(0).result())
            if z.eof: break
buf = b''; it = pieces()
def read(n):
    global buf
    if not buf: buf = next(it)
    d = buf[:n]; buf = buf[n:]; return d
head = b''
while len(head) < 1 << 20: head += read((1 << 20) - len(head))
p = 0
while True:
    t, l = struct.unpack_from('<HH', head, p)
    if t == 5: break
    p += 4 + l
r = [(head[o:o + 32].split(b'\0')[0].decode().strip('/'), struct.unpack_from('<Q', head, o + 47)[0], head[o + 55:o + 87].hex()) for o in range(p + 4, p + 4 + l, 87)]
at = SIZE - sum(x[1] for x in r); buf = head[at:] + buf
for name, size, want in r:
    f = open(f'{out}/{name}.img', 'wb') if name in ('system', 'chip_prod', 'sys_prod', 'vendor', 'cust') else None; h = hashlib.sha256(); left = size
    while left:
        d = read(min(left, 1 << 22)); left -= len(d)
        if f: f.write(d); h.update(d)
    if f:
        f.close()
        if h.hexdigest() != want: raise SystemExit(name + ' is damaged')
        print(name, size, flush=True)
