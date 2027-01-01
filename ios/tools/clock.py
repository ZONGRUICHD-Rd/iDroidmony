#!/usr/bin/env python3
# clock.py KERNEL: lets the scheduler's clock of a ready-made kernel be told a slower rate again, as ios/guest/kernel.sh does it in the source. While HarmonyOS starts, time runs slower in the machine (slow.c: a faster rate);
# afterwards Linux refused to go back, so that its scheduler went on counting a third of the time: each program kept a processor three times as long as meant, and the figures about who is busy were wrong.
#   sched_clock_register: if (cd.rate > rate) return;   ->   the return is never taken
import struct, sys
p = sys.argv[1]; d = bytearray(open(p, 'rb').read())
old = struct.pack('<4I', 0xeb02011f, 0x54000049, 0xd65f03c0, 0xd10203ff); new = struct.pack('<4I', 0xeb02011f, 0x14000002, 0xd65f03c0, 0xd10203ff) # cmp x8, x2; b.ls +8 -> b +8; ret; sub sp, sp, #0x80
if d.count(new) == 1 and not d.count(old): print('clock: done already'); sys.exit()
at = d.find(old); text = d.find(b'\x016sched_clock: %u bits'); assert d.count(old) == 1 and text > 0, 'not the kernel that is known here'
w = struct.unpack_from('<I', d, at - 8)[0]; assert w & 0x9f00001f == 0x90000008 and struct.unpack_from('<I', d, at - 4)[0] & 0xffc003ff == 0xf9400108, 'not that function' # adrp x8; ldr x8, [x8, ..]: the rate so far
ok = False # the function that says "sched_clock: %u bits" is the one
for i in range(at, at + 0x240, 4):
    v, n = struct.unpack_from('<2I', d, i)
    if v & 0x9f000000 == 0x90000000:
        m = (v >> 5 & 0x7ffff) << 2 | v >> 29 & 3; m -= (m >> 20) << 21; ok |= (i & ~0xfff) + (m << 12) == text & ~0xfff and n & 0xffc00000 == 0x91000000 and n >> 10 & 0xfff == text & 0xfff
assert ok, 'not that function'; d[at:at + 16] = new; open(p, 'wb').write(d); print('clock: %#x' % at)
