#!/bin/sh
# measure.sh IPA FIRMWARE OUT [MINUTES]: HarmonyOS itself in the simulator of a Mac with Apple's processor, with Droidmony's own engine: how long until it runs, how much is translated, and pictures of it. FIRMWARE: a folder of ios/tools' images (.github/engine-try/firmware.py).
# The processors draw (graphics 0): the simulator's Metal can not look at the machine's memory. So it says something about the engine on Apple's chip, nothing about pictures per second on a phone.
set -e; cd "$(dirname "$0")/../.."; I=$1; F=$2; O=$3; M=${4:-7}; ID=moe.n4tsu.droidmony.ios; W=build/ios/measure; rm -rf "$W" "$O"; mkdir -p "$W" "$O"
SIMULATOR=1 sh ios/app.sh "$W/Droidmony.app" > /dev/null; unzip -qo "$I" -d "$W/ipa"; P=$W/ipa/Payload/Droidmony.app; A=$W/Droidmony.app; cp -R "$P/guest" "$A/"; mkdir -p "$A/Frameworks"; cp -R "$P"/Frameworks/*.framework "$A/Frameworks/"; rm -rf "$W/ipa"
python3 - "$A"/Frameworks/*.framework <<'P'
import os, struct, sys
for d in sys.argv[1:]:
    f = os.path.join(d, os.path.basename(d)[:-10]); b = bytearray(open(f, 'rb').read()); at = 32
    for _ in range(struct.unpack_from('<I', b, 16)[0]):
        c, n = struct.unpack_from('<II', b, at)
        if c == 0x32: struct.pack_into('<I', b, at + 8, 7) # LC_BUILD_VERSION: iOS -> its simulator
        at += n
    open(f, 'wb').write(b)
P
for f in "$A"/Frameworks/*.framework; do codesign --force -s - "$f" 2> /dev/null; done; codesign --force -s - "$A"
D=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k for d in v if "Pro" in d["name"] and "iPhone" in d["name"]))')
xcrun simctl boot "$D" 2> /dev/null || true; xcrun simctl bootstatus "$D" -b > /dev/null; xcrun simctl uninstall "$D" $ID 2> /dev/null || true; xcrun simctl install "$D" "$A"; C=$(xcrun simctl get_app_container "$D" $ID data); H="$C/Library/Application Support/HarmonyOS"; L=$C/Documents/Logs; mkdir -p "$H"
for f in "$F"/*.img; do cp -c "$f" "$H/"; done; echo "measured" > "$H/firmware.txt" # the copies take no room
P=$(xcrun simctl launch "$D" $ID -startNow YES -jitAnyway YES -graphics 0 -memory 4096 -cores 4 -news NO | sed 's/.*: //'); T0=$(date +%s); N=0; S=30; (sleep 75; sample "$P" 5 1 -file "$O/sample.txt" > /dev/null 2>&1) & # where its threads are, in the busiest minute
while [ $N -lt $((M * 60)) ]; do sleep 5; N=$(($(date +%s) - T0)); xcrun simctl spawn "$D" launchctl list | grep -q "$ID" || { echo "the app has ended after $N s"; break; }; if [ $N -ge $S ]; then S=$((S + 60)); xcrun simctl io "$D" screenshot "$O/$(printf %04d $N).png" > /dev/null 2>&1 || true; fi; done
cp "$L"/*.log "$O/" 2> /dev/null || true; cp ~/Library/Logs/DiagnosticReports/Droidmony*.ips "$O/" 2> /dev/null || true; xcrun simctl uninstall "$D" $ID || true; xcrun simctl shutdown "$D" || true; rm -rf "$W"
python3 - "$O" <<'P'
import re, sys
q = open(sys.argv[1] + '/qemu.log', errors='replace').read(); m = open(sys.argv[1] + '/machine.log', errors='replace').read(); b = t = w = 0; by = {}; first = None
for h, mi, s, n, ms, pl in re.findall(r'^(\d+):(\d+):(\d+) translated (\d+) blocks in [\d.]+ s, which took the processors (\d+) ms(?: \((\d+))?', q, re.M):
    at = int(h) * 3600 + int(mi) * 60 + int(s); first = at if first is None else first; k = (at - first) % 86400 // 60; by[k] = by.get(k, 0) + int(n); b += int(n); t += int(ms); w += int(pl or 0)
print('translated: %.2f million pieces, %.1f s of processor, %.1f of them for placing it' % (b / 1e6, t / 1e3, w / 1e3)); print('by minute:', ' '.join('%d:%.2fM' % (k, v / 1e6) for k, v in sorted(by.items())))
for l in m.splitlines() + q.splitlines():
    if re.search(r' (apps|state|asleep|ready|shown) |desktop|first picture|HarmonyOS starts|libraries:|busy \d|runs|signal|apps ', l): print(l[:200])
P
