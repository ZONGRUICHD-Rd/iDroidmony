#!/usr/bin/env python3
"""adjust.py HOST-PROGRAM FIRMWARE: does ios/guest/prepare.cc change the firmware's files as Firmware.kt does on Android? FIRMWARE is a folder with the unpacked parts (system, vendor, ...); HOST-PROGRAM runs prepare.cc's `--adjust` here."""
import json, os, re, struct, subprocess, sys, tempfile
H, F = sys.argv[1:3]; ok = True
def ours(kind, path, *more):
    with tempfile.TemporaryDirectory() as d: o = d + '/o'; subprocess.run([H, '--adjust', kind, path, o, *more], check=True); return [open(x, 'rb').read() for x in (o, o + '.stubs') if os.path.exists(x)]
def say(n, good):
    global ok; ok &= good; print('same' if good else 'DIFFERENT', n)
def sound(s): # Firmware.sound, expression by expression
    m = re.search(r'<adapter name="primary".*?</adapter>', s, re.S)
    if not m: return s
    p = m[0]; gone = [x[1] for x in re.finditer(r'<pipe name="(\w+)".*?</pipe>', p, re.S) if re.search('FLAG_(FAST|LOWPOWER|VOIP)', x[0])]
    for n in gone: p = re.sub(r'\s*<pipe name="%s".*?</pipe>' % n, '', p, flags=re.S)
    p = re.sub(r'supportPipes="([^"]*)"', lambda m: 'supportPipes="' + ','.join(x for x in m[1].split(',') if x.strip() not in gone) + '"', p); return s[:m.start()] + p + s[m.end():]
f = F + '/vendor/etc/audio/audio_policy_config.xml'; a = open(f).read(); b = ours('sound', f)[0].decode(); say('sound', b == sound(a) and b != a)
f = F + '/system/system/etc/init/resource_schedule_service.cfg'; a = json.load(open(f)); b = json.loads(ours('bare', f)[0]); a['services'] = [x for x in a['services'] if not (len(x.get('path', [])) == 1 and x['path'][0].endswith('/hdf_devhost'))]; say('bare', a == b)
f = F + '/system/system/etc/app/install_list.json'; a = json.load(open(f))['install_list']; b = json.loads(ours('apps', f)[0])['install_list']; say('apps: %d of %d' % (len(b), len(a)), 0 < len(b) < len(a) and all(x in a for x in b) and any(x['app_dir'].endswith('/SceneBoard') for x in b))
def library(fw, entry, ours): # Firmware.library, line by line
    d=bytearray(open(fw,'rb').read())
    g=lambda f,o:struct.unpack_from('<'+f,d,o)[0]
    off=g('Q',32); n=g('H',56); ph=[(g('I',off+56*i),g('I',off+56*i+4),g('Q',off+56*i+8),g('Q',off+56*i+16),g('Q',off+56*i+32),g('Q',off+56*i+40)) for i in range(n)]
    end=(max(p[3]+p[5] for p in ph if p[0]==1)+4095)&~4095; s=bytearray(struct.pack('<Q',entry))
    def w(*x): s.extend(struct.pack('<%dI'%len(x),*[v&0xffffffff for v in x]))
    w(0xa9bf47f0,0x58000010|((-3&0x7ffff)<<5),0xd61f0200,0xd503201f); jump=lambda op,x:op|((x>>2)&0x3ffffff); count=0
    for t,f,o,va,fs,ms in ph:
        if t!=1 or not f&1: continue
        for i in range(fs//4):
            if g('I',o+4*i)!=0xd4000001: continue
            nr=-1
            for k in range(1,24):
                if i<k: break
                y=g('I',o+4*(i-k)); m=y&0xffe0001f
                if m in(0xd2800008,0x52800008): nr=(y>>5)&0xffff; break
                if y&31==8 and (y>>24)&0x7f in(0x2a,0x11,0x0b): break
            a=len(s); site=va+4*i; st=end+a
            if nr==220 and i>=5 and g('I',o+4*(i-5))==0xd3407c40: w(0x52800000|16,0x72a00000|(0x7e02<<5)|16,0x8a300000,0xd4000001,jump(0x14000000,site+4-(st+16)),0xd503201f)
            elif nr>=0 and nr not in ours: continue
            else: w(0xa9bf7bfd,jump(0x94000000,8-(a+4)),0xa8c17bfd,jump(0x14000000,site+4-(st+12)))
            struct.pack_into('<I',d,o+4*i,jump(0x14000000,st-site)); count+=1
    return bytes(d), bytes(s), count
e = open('build/msh.entry').read().split()[0]; f = F + '/system/system/lib/ld-musl-aarch64.so.1'; c = library(f, int(e, 0), {int(x) for x in re.findall(r'X\((\d+)', open('runtime/calls.h').read())}); r = ours('library', f, e, 'runtime/calls.h'); say('library: %d calls' % c[2], r == list(c[:2]))
sys.exit(not ok)
