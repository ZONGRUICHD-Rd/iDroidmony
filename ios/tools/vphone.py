#!/usr/bin/env python3
"""vphone.py IPA OUT [key=value ...]: iDroidmony in the running virtual iPhone (vphone.sh start). Puts the IPA in, with empty disks instead of HUAWEI's as start.sh does, starts the machine and brings pictures and logs to OUT.
JIT is made ready as on a phone: a debugger holds the app and answers it just as ios/App/jit.js does in StikDebug. key=value: the app's switches, such as graphics=0."""
import base64, json, os, plistlib, re, shutil, socket, struct, subprocess, sys, threading, time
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
def main():
    ipa, out = sys.argv[1:3]; os.makedirs(out, exist_ok=True); i = rpc('device.info'); print('iOS', i['ios_version'], i['ios_build'], i['model'], i['memory_bytes'] >> 20, 'MB,', i['processor_count'], 'cores', i.get('developer_mode')); rpc('screen.unlock')
    push(signed(ipa, 'build/vphone'), '/private/var/tmp/app.ipa'); print({k: v for k, v in rpc('apps.install', path='/private/var/tmp/app.ipa').items() if k in ('method', 'msg', 'registration', 'upgraded')})
    print('rights:', sorted((rpc('apps.info', bundle_id=ID).get('entitlements') or {}))); home = rpc('apps.data_dir', bundle_id=ID)['data_path']; firm = f'{home}/Library/Application Support/HarmonyOS'
    for d in (f'{home}/Library/Application Support', firm, f'{home}/Library/Preferences'): rpc('files.mkdir', path=d); own(d)
    with open('build/vphone/empty', 'wb') as f: f.truncate(4 << 20)
    for n in ('system', 'chip_prod', 'sys_prod', 'vendor'): push('build/vphone/empty', f'{firm}/{n}.img'); own(f'{firm}/{n}.img')
    rpc('files.write', path=f'{firm}/firmware.txt', content='test'); own(f'{firm}/firmware.txt'); d = {'memory': 2048, 'cores': 3}
    for a in sys.argv[3:]: k, v = a.split('='); d[k] = int(v) if v.lstrip('-').isdigit() else v == 'yes' if v in ('yes', 'no') else v
    p = f'{home}/Library/Preferences/{ID}.plist'; rpc('files.write', path=p, content=base64.b64encode(plistlib.dumps(d, fmt=plistlib.FMT_BINARY)).decode(), encoding='base64'); own(p); print('switches:', d)
    rpc('apps.terminate', bundle_id=ID); pid = rpc('apps.launch', bundle_id=ID)['pid']; print('the app is there:', pid); time.sleep(3); say(t='screenshot', path=os.path.abspath(f'{out}/0.png'))
    g = Debugger(); g.hold(pid); time.sleep(4); say(t='screenshot', path=os.path.abspath(f'{out}/1.png'))
    for w in ('Start', 'Use JIT and start', '启动', '使用JIT启动'):
        try: rpc('ui.tap_element', text=w, match='exact'); print('tapped:', w); break
        except RuntimeError as e: print(e)
    g.serve()
    for n in (5, 15, 30): time.sleep(n if n == 5 else 10); say(t='screenshot', path=os.path.abspath(f'{out}/{n}.png')); 
    print('still there:', rpc('processes.list', filter='Droidmony').get('total'))
    try: logs = rpc('files.find', root=f'{home}/Documents', pattern='*.log')['matches']
    except RuntimeError as e: logs = []; print(e)
    for m in logs:
        m = m if isinstance(m, str) else m['path']; here = os.path.abspath(f'{out}/{os.path.basename(m)}'); say(t='pull', path=m, local=here); print('==', os.path.basename(m)); print('\n'.join(l[:300] for l in open(here, errors='replace').read().splitlines()[-60:]))
    for c in rpc('logs.crashes', limit=200)['crashes']:
        c = c if isinstance(c, str) else c.get('path', '')
        if 'Droidmony' in c: print('== ended:', c); say(t='pull', path=c, local=os.path.abspath(f'{out}/{os.path.basename(c)}'))
main()
