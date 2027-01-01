"""sum.py FOLDER: how much was translated in each minute of a run, and what the machine says of its libraries and of its processors."""
import re, sys
t = put = 0; blocks = {}; ms = {}; last = None
for l in open(sys.argv[1] + '/qemu.log', errors='replace'):
    m = re.search(r'(\d+):(\d+):(\d+) translated (\d+) blocks in ([\d.]+) s, which took the processors (\d+) ms(?: \((\d+))?', l)
    if not m: continue
    h, i, s, n = map(int, m.groups()[:4]); at = h * 3600 + i * 60 + s; last = at if last is None else last; k = (at - last) % 86400 // 60; blocks[k] = blocks.get(k, 0) + n; ms[k] = ms.get(k, 0) + int(m[6]); put += int(m[7] or 0)
a = 0
for k in sorted(blocks): a += blocks[k]; print('minute %2d: %8d blocks, %6.1f s of processor, %9d in all' % (k, blocks[k], ms[k] / 1000, a))
print('of the processors\' time %.1f s went into placing the code' % (put / 1000))
for l in open(sys.argv[1] + '/events.log', errors='replace'):
    if re.search(r' (apps|state|asleep|ready|shown) ?', l): print('after %4s s: %s' % tuple(l.rstrip()[:160].split(' ', 1)))
for l in open(sys.argv[1] + '/serial.log', errors='replace'):
    if re.search(r'libraries: |busy \d+%|desktop|HarmonyOS starts', l): print(l.rstrip()[:260])
for l in open(sys.argv[1] + '/qemu.log', errors='replace'):
    if l.startswith(('signal ', '  the instruction')): print('the engine fell: ' + l.strip()); t = 1
sys.exit(t)
