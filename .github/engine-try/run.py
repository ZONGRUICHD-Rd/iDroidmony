"""run.py ENGINE GUEST FIRMWARE MINUTES: starts the machine as the app on a phone does and tells what it does; where nothing goes on any more, where it is."""
import os, re, select, socket, struct, subprocess, sys, time, zlib
Q, G, F, M = sys.argv[1], os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3]), float(sys.argv[4]); EXTRA = os.environ.get('EXTRA', ''); SMP = os.environ.get('CPUS', '4')
os.makedirs('w', exist_ok=True); os.chdir('w')
d = zlib.decompress(open(G + '/data.sparse', 'rb').read(), -15); n, = struct.unpack_from('<Q', d, 8); i = 16
with open('data.img', 'wb') as f:
    f.truncate(n)
    while i < len(d): a, l = struct.unpack_from('<QQ', d, i); i += 16; f.seek(a); f.write(d[i:i + l]); i += l
words = 'console=ttyAMA0 loglevel=6 panic=-1 print-fatal-signals=1 drmy.apps=few drmy.battery=70 drmy.charging=2 drmy.dpi=213 drmy.h=1040 drmy.hz=30 drmy.slow=' + os.environ.get('SLOW', '0') + ' drmy.w=480 drmy.zone=Asia/Singapore ' + EXTRA
c = [Q, G + '/kernel', G + '/initrd', '.', words] + [f'{p}={F}/{p}.img' for p in ('system', 'chip_prod', 'sys_prod', 'vendor', 'cust')] + [f'guest={G}/guest.erofs', 'data:=data.img']
t0 = time.time(); q = subprocess.Popen(c, stdout=open('qemu.log', 'w'), stderr=subprocess.STDOUT); s = None; seen = 0; said = b''
def tell(x): print('%5d s  %s' % (time.time() - t0, x), flush=True)
def cpu():
    r = {}
    try:
        for t in os.listdir(f'/proc/{q.pid}/task'): x = open(f'/proc/{q.pid}/task/{t}/stat').read(); k = x[x.rfind(')') + 2:].split(); r[t] = int(k[11]) + int(k[12])
    except OSError: pass
    return r
def pump(sec, until=None):
    global s, said
    end = time.time() + sec; got = b''
    while time.time() < end:
        if q.poll() is not None: return None
        if s is None:
            try: s = socket.socket(socket.AF_UNIX); s.connect('ctl')
            except OSError: s = None; time.sleep(.5); continue
        if select.select([s], [], [], .5)[0]:
            try: b = s.recv(65536)
            except OSError: b = b''
            if not b: s = None; time.sleep(.5); continue
            said += b
            while b'\n' in said:
                l, said = said.split(b'\n', 1)
                if until and l.startswith(until): return l.decode(errors='replace').split(' ', 2)[2].replace('\\n', '\n')
                if not l.startswith((b'R ', b'film')): open('events.log', 'a').write('%d %s\n' % (time.time() - t0, l.decode(errors='replace')[:200])); tell('event ' + l.decode(errors='replace')[:200])
    return None
def ask(cmd, sec=60, kind='X'):
    n = str(int(time.time() * 1000) % 1000000)
    if s is None: return 'no line to the machine'
    s.send(f'{kind} {n} {cmd}\n'.encode()); return pump(sec, f'R {n} '.encode()) or '(no answer)'
def look():
    B = '/g/busybox mkdir -p /b; [ -e /b/ls ] || /g/busybox --install -s /b; export PATH=/b; '
    for x in ('uptime; free -m | head -2; ps -o pid,stat,time,args | grep -v "\\]$" | cut -c1-110 | tail -n 60', 'a(){ cat /proc/[0-9]*/stat; }; a >/drmy/1; sleep 5; a >/drmy/2; awk \'{i=index($0,"("); n=$1; sub(/^.*\\) /,""); split($0,f," "); v=f[12]+f[13]; if(FILENAME=="/drmy/1")u[n]=v; else if(v>u[n])print v-u[n],n}\' /drmy/1 /drmy/2 | sort -rn | head -12 | while read v p; do echo "$v $p $(cat /proc/$p/comm) $(cat /proc/$p/wchan)"; done', 'tail -n 25 /drmy/c/run/kmsg | cut -c1-220', 'for f in /drmy/c/run/*.log; do echo "-- $f"; tail -n 6 $f | cut -c1-220; done; dmesg | tail -n 15 | cut -c1-200'): print('==', x[:50], flush=True); print(ask(B + x), flush=True)
    if os.environ.get('VULKAN'):
        for x in ('hilog -x | grep -iE "mshvk|mshbuf|vulkan|MESA|C014|DFX_|cppcrash" | grep -v foundation | tail -n 150 | cut -c1-260', 'ls -lt /data/log/faultlog/faultlogger /data/log/faultlog/temp | head -40', 'for f in $(ls -t /data/log/faultlog/faultlogger/*-render_service-* | head -n 1); do echo "-- $f"; head -c 29000 $f | cut -c1-220; done', 'ls -la /vendor/lib64/passthrough/ /dev/dri/; cat /vendor/lib64/passthrough/rows'): print('== ' + x[:60], flush=True); print(ask(x, 90, 'C'), flush=True)
    print('== hilog', flush=True); print(ask('hilog -x | tail -n 60 | cut -c1-230', 90, 'C'), flush=True)
def grid(n=20, m=36): # the last picture, very coarse: red, green and blue in 16 steps; to compare one way of drawing with another
    try: b = open('shot.ppm', 'rb').read(); h, p = b.split(b'\n', 1); w, t = map(int, h.split()[1:3])
    except (OSError, ValueError, IndexError) as e: return tell('no picture: %r' % e)
    if len(p) < w * t * 3: return tell('no whole picture')
    k = lambda n, d: struct.pack('>I', len(d)) + n + d + struct.pack('>I', zlib.crc32(n + d)); os.makedirs('shots', exist_ok=True)
    open('shots/%04d.png' % (time.time() - t0), 'wb').write(b'\x89PNG\r\n\x1a\n' + k(b'IHDR', struct.pack('>IIBBBBB', w, t, 8, 2, 0, 0, 0)) + k(b'IDAT', zlib.compress(b''.join(b'\0' + p[y * w * 3:(y + 1) * w * 3] for y in range(t)))) + k(b'IEND', b''))
    r = []
    for y in range(m):
        l = ''
        for x in range(n):
            c = [0, 0, 0]; k = 0
            for v in range(y * t // m, (y + 1) * t // m, 5):
                for u in range(x * w // n, (x + 1) * w // n, 5): o = (v * w + u) * 3; k += 1; c = [c[i] + p[o + i] for i in range(3)]
            l += ' %x%x%x' % tuple(c[i] // max(k, 1) // 16 for i in range(3))
        r.append(l)
    tell('the picture, %dx%d' % (w, t)); print('\n'.join(r), flush=True)
marks = [float(x) * 60 for x in os.environ.get('LOOK', '4,12,25,39').split(',')]; before = cpu(); minute = 3
while time.time() - t0 < M * 60 and q.poll() is None:
    pump(20); now = cpu(); top = sorted((now[t] - before.get(t, 0) for t in now), reverse=True)[:8]; before = now
    try: rss = int(re.search(r'VmRSS:\s+(\d+)', open(f'/proc/{q.pid}/status').read())[1]) // 1024
    except (OSError, TypeError): rss = 0
    tell('%d MB, %s pictures, threads busy %s %%' % (rss, open('pictures').read().strip() if os.path.exists('pictures') else 0, ' '.join(str(x // 20) for x in top)))
    if int((time.time() - t0) // 60) >= minute: minute += 2; grid(); tell('libraries: ' + ask('/new/msh -l /drmy/c/root 2>&1', 20))
    x = open('serial.log', errors='replace').read()
    if len(x) > seen: print('\n'.join(l for l in x[seen:].splitlines() if not re.search(r'\] x\d+ *:', l))[-3500:], flush=True); seen = len(x)
    if marks and time.time() - t0 > marks[0]:
        marks.pop(0)
        try: look()
        except Exception as e: tell(repr(e))
tell('the engine: %s' % q.poll()); print(open('qemu.log').read()[-3000:])
if q.poll() is None and sys.platform == 'darwin': subprocess.run(['sample', str(q.pid), '3', '-mayDie'], timeout=120); q.kill()
elif q.poll() is None: subprocess.run(['sudo', 'gdb', '-p', str(q.pid), '-batch', '-ex', 'thread apply all bt 12'], timeout=120); q.kill()
