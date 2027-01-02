#!/usr/bin/env python3
"""vphone.py IPA OUT [key=value ...]: iOSmony in the running virtual iPhone (vphone.sh start). Puts the IPA in, with empty disks instead of HUAWEI's as start.sh does, starts the machine and brings pictures and logs to OUT.
JIT is made ready as on a phone: a debugger holds the app and answers it just as ios/App/jit.js does in StikDebug. key=value: the app's switches, such as graphics=0."""
import gzip, base64, json, os, plistlib, re, shutil, socket, struct, subprocess, sys, threading, time
ID = 'moe.n4tsu.droidmony.ios'; BOX = os.path.expanduser('~/.vphone/machines/droidmony/vphone.sock')
def say(**what):
    s = socket.socket(socket.AF_UNIX); s.settimeout(300); s.connect(BOX); s.sendall(json.dumps(what).encode() + b'\n'); f = s.makefile('rb'); a = json.loads(f.readline()); s.close()
    if not a.get('ok'): raise RuntimeError(f"{what.get('method') or what['t']}: {a.get('error')}")
    return a.get('result') or {}
def rpc(method, **params): return say(t='rpc', method=method, params=params)
def push(here, there): say(t='push', local=os.path.abspath(here), path=there)
def own(*paths):
    for p in paths: rpc('files.chown', path=p, owner='501:501')
class Debugger:
    """What jit.js does, with the virtual iPhone's own debug server, reached at a forwarded port."""
    PORT = 18222
    def __init__(self):
        have = rpc('script.eval', source="try { String(JSON.stringify(fs.stat('/usr/libexec/debugserver'))) } catch (e) { 'none: ' + e }").get('result'); print('debug server:', have); self.ended = None
        def serve(): self.ended = rpc('script.eval', source=f"JSON.stringify(proc.run('/usr/libexec/debugserver', ['0.0.0.0:{self.PORT}'], ''))", timeout_ms=280000)
        threading.Thread(target=serve, daemon=True).start(); time.sleep(2); self.s = socket.create_connection(('127.0.0.1', self.PORT), 10); self.s.settimeout(60); self.b = b''; self.ack = True
        self.s.sendall(b'+'); print('no acks:', self.ask('QStartNoAckMode')); self.ack = False; self.ask('QThreadSuffixSupported')
    def put(self, w): return b'$' + w.encode() + b'#%02x' % (sum(w.encode()) & 255)
    def get(self):
        while True:
            m = re.search(rb'\$([^#]*)#..', self.b, re.S)
            if m:
                self.b = self.b[m.end():]
                if self.ack: self.s.sendall(b'+')
                return m.group(1).decode('latin1')
            d = self.s.recv(65536)
            if not d: raise RuntimeError(f'the debug server has gone: {self.ended}')
            self.b += d
    def ask(self, w): self.s.sendall(self.put(w)); return self.get()
    def hold(self, pid): a = self.ask(f'vAttach;{pid:x}'); print('attached:', a[:60]); assert a[:1] in 'OTS' and a[:1], a; self.s.sendall(self.put('c'))
    def serve(self):
        while True:
            stop = self.get(); print('stop:', stop[:40]); f = dict(w.split(':', 1) for w in stop[3:].split(';') if ':' in w); n = lambda k: struct.unpack('<Q', bytes.fromhex(f[k]))[0]
            if stop[:1] != 'T' or '20' not in f: raise RuntimeError(f'unexpected: {stop[:200]}')
            if f.get('metype') == '5': self.s.sendall(self.put('c' if stop[1:3] in ('11', '13') else f"vCont;S{stop[1:3]}:{f['thread']};c")); continue
            word = self.ask(f'm{n("20"):x},4'); assert word == '200d20d4', f"not ours: exception {f.get('metype')}, {word}"; at, size = n('00'), n('01'); t = time.time(); pages = range(at, at + size, 0x4000)
            for i in range(0, len(pages), 256):
                part = pages[i:i + 256]; self.s.sendall(b''.join(self.put(f'M{p:x},1:69') for p in part))
                for p in part: a = self.get(); assert a == 'OK', f'page {p:x}: {a}'
            print(f'JIT: {size >> 20} MB at {at:x} made ready in {time.time() - t:.1f} s'); print('over the brk:', self.ask(f"P20={struct.pack('<Q', n('20') + 4).hex()};thread:{f['thread']};"), 'left:', self.ask('D')); self.s.close(); return
def signed(ipa, work):
    shutil.rmtree(work, ignore_errors=True); os.makedirs(work); subprocess.run(['ditto', '-x', '-k', ipa, work], check=True); app = f'{work}/Payload/Droidmony.app'
    for f in sorted(os.listdir(f'{app}/Frameworks')): subprocess.run(['codesign', '-f', '-s', '-', f'{app}/Frameworks/{f}'], check=True, stderr=subprocess.DEVNULL)
    subprocess.run(['codesign', '-f', '-s', '-', '--entitlements', 'ios/App/entitlements.plist', app], check=True, stderr=subprocess.DEVNULL)
    out = os.path.abspath(f'{work}/signed.ipa'); subprocess.run(['zip', '-qry', out, 'Payload'], cwd=work, check=True); return out
def size(path): r = rpc('script.eval', source=f"try {{ String(fs.stat({json.dumps(path)}).size) }} catch (e) {{ '-1' }}").get('result'); return int(re.sub(r'[^0-9-]', '', r or '') or -1)
def shot(out, n): say(t='screenshot', path=os.path.abspath(f'{out}/{n}.png'))
def tap(*words):
    for w in words:
        try: rpc('ui.tap_element', text=w, match='exact'); print('tapped:', w); return True
        except RuntimeError as e: why = e
    print(why); return False
def launch(): rpc('apps.terminate', bundle_id=ID); rpc('screen.unlock'); pid = rpc('apps.launch', bundle_id=ID)['pid']; print('the app is there:', pid); time.sleep(3); return pid
def logs(home, out, lines):
    for m in rpc('files.find', root=f'{home}/Documents', pattern='.log')['matches']:
        m = m if isinstance(m, str) else m['path']; m = m if m.startswith('/') else f'{home}/Documents/{m}'; here = os.path.abspath(f'{out}/{os.path.basename(m)}'); say(t='pull', path=m, local=here)
        if not os.path.basename(m).startswith('last-'): print('==', os.path.basename(m)); print('\n'.join(l[:300] for l in open(here, errors='replace').read().splitlines()[-lines:]))
    for c in rpc('logs.crashes', limit=200)['crashes']:
        c = c if isinstance(c, str) else c.get('path', '')
        if 'Droidmony' in c: print('== ended:', c); say(t='pull', path=c, local=os.path.abspath(f'{out}/{os.path.basename(c)}'))
def switches(home, d):
    """The app's own, all others are forgotten."""
    p = f'{home}/Library/Preferences/{ID}.plist'; rpc('files.write', path=p, content=base64.b64encode(plistlib.dumps(d, fmt=plistlib.FMT_BINARY)).decode(), encoding='base64'); own(p); print('switches:', d)
    for q in rpc('processes.list', filter='cfprefsd')['processes']: rpc('processes.kill', pid=q['pid'], force=True) # it remembers the last ones; the system starts it again
    time.sleep(2)
def fetch(out, pc=False):
    """HarmonyOS itself, as its user gets it: the app's own button. Only the virtual iPhone keeps it. pc: that of a computer, for the HarmonyOS "box=1 kind-1=pc"."""
    os.makedirs(out, exist_ok=True); home = rpc('apps.data_dir', bundle_id=ID)['data_path']; firm = f'{home}/Library/Application Support/HarmonyOS'
    firm += '/pc-' if pc else '/'
    if size(f'{firm}system.img') > 1 << 30 and size(f'{firm}firmware.txt') > 0: print('it is there already'); return
    rpc('apps.terminate', bundle_id=ID)
    for n in ('system.img', 'chip_prod.img', 'sys_prod.img', 'vendor.img', 'firmware.txt'):
        if size(f'{firm}{n}') >= 0: rpc('files.remove', path=f'{firm}{n}')
    if pc: switches(home, {'box': 1, 'boxes': [1], 'kind-1': 'pc'})
    launch(); shot(out, 'before'); assert tap('Download HarmonyOS', '下载HarmonyOS'); t = time.time()
    while time.time() - t < 5400:
        time.sleep(30); n = size(f'{firm}firmware.txt'); free = shutil.disk_usage(os.path.expanduser('~')).free >> 30; print(f'{time.time() - t:.0f} s: system {size(f"{firm}system.img") >> 20} MB; the Mac has {free} GB free', flush=True)
        if n > 0: shot(out, 'after'); print('fetched:', {x: size(f'{firm}{x}.img') >> 20 for x in ('system', 'chip_prod', 'sys_prod', 'vendor', 'cust')}); return
        if free < 8: rpc('apps.terminate', bundle_id=ID); raise SystemExit("the Mac's disk is nearly full: given up")
        if not rpc('processes.list', filter='Droidmony').get('total'): shot(out, 'after'); logs(home, out, 40); raise SystemExit('the app has ended')
        if int(time.time() - t) % 300 < 31: shot(out, 'now')
    raise SystemExit('it takes too long')
def spent():
    """Seconds of processor the app has taken, all its threads together: what makes a phone warm, as far as it can be seen here."""
    return sum(p.get('cpu_seconds') or 0 for p in rpc('processes.list', filter='Droidmony')['processes'] if 'Droidmony' in json.dumps(p))
def do(out, steps):
    """Steps in the running app, parted by ";": tap X Y | swipe X Y X Y [MS] | wait S | shot NAME | from (the count begins) | to NAME (what the time since then has cost) | log N | run COMMAND | again | open | press NAME|OTHER NAME | find PATTERN | proc. Places in pixels of the screen (1179x2556)."""
    os.makedirs(out, exist_ok=True); home = rpc('apps.data_dir', bundle_id=ID)['data_path']; a = None; here = os.path.abspath(f'{out}/qemu.log'); quiet = {'screen': False}
    def log(): say(t='pull', path=f'{home}/Documents/Logs/qemu.log', local=here); return open(here, errors='replace').read().splitlines()
    for x in [x for x in steps.split(';') if x.strip()]:
        w = x.split()
        if w[0] == 'tap': say(t='tap', x=int(w[1]), y=int(w[2]), **quiet)
        elif w[0] == 'swipe': say(t='swipe', x1=int(w[1]), y1=int(w[2]), x2=int(w[3]), y2=int(w[4]), ms=int(w[5]) if len(w) > 5 else 300, **quiet)
        elif w[0] == 'wait': time.sleep(float(w[1]))
        elif w[0] == 'shot': shot(out, w[1])
        elif w[0] == 'from': a = (time.time(), spent(), len(log()))
        elif w[0] == 'to':
            t = time.time() - a[0]; c = spent() - a[1]; l = log()[a[2]:]; print(f'## {w[1]}: {t:.1f} s, processors {100 * c / t:.0f} % of one', flush=True)
            for y in l:
                if re.match(r'screen:|shaders:|signal|end:|stopped|cost:|graphics: vkr: \d|.*translated', y): print('  ', y[:520])
        elif w[0] == 'log': print('\n'.join(x[:400] for x in log()[-int(w[1]):]))
        elif w[0] == 'again': # the app is started once more
            rpc('apps.terminate', bundle_id=ID); pid = launch(); g = Debugger(); g.hold(pid); time.sleep(2); tap('Start', '启动'); g.serve()
        elif w[0] == 'away': rpc('apps.launch', bundle_id='com.apple.Preferences'); time.sleep(float(w[1])); rpc('apps.launch', bundle_id=ID); time.sleep(2) # the app lies in the background for so many seconds
        elif w[0] == 'open': launch() # the app's own pages, without starting HarmonyOS
        elif w[0] == 'press': tap(*' '.join(w[1:]).split('|')) # what has this name on the app's pages, or one of several names
        elif w[0] == 'find': print('\n'.join('   ' + y[:700] for y in log() if re.search(' '.join(w[1:]), y)), flush=True) # lines of the engine's log
        elif w[0] == 'run': # in HarmonyOS, with the switch asks=yes
            q = f'{home}/Documents/Logs/'; rpc('files.remove', path=q + 'answer.txt') if size(q + 'answer.txt') >= 0 else None; rpc('files.write', path=q + 'ask.txt', content=x.strip()[4:]); own(q + 'ask.txt'); t = time.time()
            while size(q + 'answer.txt') < 0 and time.time() - t < 30: time.sleep(1)
            if size(q + 'answer.txt') >= 0: time.sleep(0.5); say(t='pull', path=q + 'answer.txt', local=f'{os.path.abspath(out)}/answer.txt'); print('>', x.strip()[4:]); print(open(f'{out}/answer.txt', errors='replace').read()[:6000], flush=True)
            else: print('> no answer:', x.strip()[4:])
        elif w[0] == 'proc': print(json.dumps(rpc('processes.list', filter='Droidmony')['processes'])[:900])
        else: raise SystemExit(f'unknown step: {w}')
    say(t='pull', path=f'{home}/Documents/Logs/machine.log', local=os.path.abspath(f'{out}/machine.log'))
def main():
    if sys.argv[1] == 'fetch': return fetch(sys.argv[2], sys.argv[3:] == ['pc'])
    if sys.argv[1] == 'do': return do(sys.argv[2], sys.argv[3])
    ipa, out = sys.argv[1:3]; d = {'memory': 2048, 'cores': 3}; minutes = 1
    for a in sys.argv[3:]: k, v = a.split('=', 1); d[k] = int(v) if v.lstrip('-').isdigit() else v == 'yes' if v in ('yes', 'no') else v
    minutes = float(d.pop('minutes', 1)); os.makedirs(out, exist_ok=True); i = rpc('device.info'); print('iOS', i['ios_version'], i['ios_build'], i['model'], i['memory_bytes'] >> 20, 'MB,', i['processor_count'], 'cores', {k: v for k, v in i.items() if re.search('disk|storage|free|capacity', k)}); rpc('screen.unlock')
    rpc('apps.terminate', bundle_id=ID) if rpc('processes.list', filter='Droidmony').get('total') else None; push(signed(ipa, 'build/vphone'), '/private/var/tmp/app.ipa'); rpc('apps.install', path='/private/var/tmp/app.ipa'); home = rpc('apps.data_dir', bundle_id=ID)['data_path']; firm = f'{home}/Library/Application Support/HarmonyOS'
    for p in (f'{home}/Library/Application Support', firm, f'{home}/Library/Preferences'): rpc('files.mkdir', path=p); own(p)
    if size(f'{firm}/system.img') <= 4 << 20: # without HarmonyOS: empty disks, about which the machine complains
        with open('build/vphone/empty', 'wb') as f: f.truncate(4 << 20)
        for n in ('system', 'chip_prod', 'sys_prod', 'vendor'): push('build/vphone/empty', f'{firm}/{n}.img'); own(f'{firm}/{n}.img')
        rpc('files.write', path=f'{firm}/firmware.txt', content='test'); own(f'{firm}/firmware.txt')
    likeness = d.pop('ext4', False) # a second HarmonyOS, for computers, whose parts are all ext4.gz: as far as the firmware is mounted
    if likeness:
        assert size(f'{firm}/pc-firmware.txt') < 0, 'the firmware of a computer is there'; d.update({'box': 1, 'boxes': [1], 'kind-1': 'pc'})
        with gzip.open('ios/test/ext4.gz') as z, open('build/vphone/ext4', 'wb') as f: f.write(z.read())
        for n in ('system', 'chip_prod', 'sys_prod', 'vendor'): push('build/vphone/ext4', f'{firm}/pc-{n}.img'); own(f'{firm}/pc-{n}.img')
        rpc('files.write', path=f'{firm}/pc-firmware.txt', content='test'); own(f'{firm}/pc-firmware.txt')
    switches(home, d); pid = launch(); g = Debugger(); g.hold(pid); time.sleep(2); shot(out, 'home'); tap('Start', '启动'); g.serve(); t = time.time(); print('started', flush=True)
    while time.time() - t < minutes * 60:
        time.sleep(15); shot(out, '%04d' % (time.time() - t))
        if not rpc('processes.list', filter='Droidmony').get('total'): print(f'the app has ended after {time.time() - t:.0f} s'); break
    logs(home, out, 90)
    if likeness:
        rpc('apps.terminate', bundle_id=ID)
        for n in ('pc-system.img', 'pc-chip_prod.img', 'pc-sys_prod.img', 'pc-vendor.img', 'pc-firmware.txt'): rpc('files.remove', path=f'{firm}/{n}')
main()
