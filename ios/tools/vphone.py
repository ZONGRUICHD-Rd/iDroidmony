#!/usr/bin/env python3
"""vphone.py IPA OUT [key=value ...]: iDroidmony in the running virtual iPhone (vphone.sh start). Puts the IPA in, with empty disks instead of HUAWEI's as start.sh does, starts the machine and brings pictures and logs to OUT.
key=value: the app's switches, such as graphics=0. They are added to startNow, memory=2048, cores=3, jitAnyway."""
import base64, json, os, plistlib, shutil, socket, subprocess, sys, time
ID = 'moe.n4tsu.droidmony.ios'; BOX = os.path.expanduser('~/.vphone/machines/droidmony/vphone.sock')
def say(**what):
    s = socket.socket(socket.AF_UNIX); s.settimeout(300); s.connect(BOX); s.sendall(json.dumps(what).encode() + b'\n'); f = s.makefile('rb'); a = json.loads(f.readline()); s.close()
    if not a.get('ok'): raise RuntimeError(f"{what.get('method') or what['t']}: {a.get('error')}")
    return a.get('result') or {}
def rpc(method, **params): return say(t='rpc', method=method, params=params)
def push(here, there): say(t='push', local=os.path.abspath(here), path=there)
def own(*paths):
    for p in paths: rpc('files.chown', path=p, owner='501:501')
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
    rpc('files.write', path=f'{firm}/firmware.txt', content='test'); own(f'{firm}/firmware.txt'); d = {'startNow': True, 'memory': 2048, 'cores': 3, 'jitAnyway': True}
    for a in sys.argv[3:]: k, v = a.split('='); d[k] = int(v) if v.lstrip('-').isdigit() else v == 'yes' if v in ('yes', 'no') else v
    p = f'{home}/Library/Preferences/{ID}.plist'; rpc('files.write', path=p, content=base64.b64encode(plistlib.dumps(d, fmt=plistlib.FMT_BINARY)).decode(), encoding='base64'); own(p); print('switches:', d)
    print('started:', rpc('apps.launch', bundle_id=ID))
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
