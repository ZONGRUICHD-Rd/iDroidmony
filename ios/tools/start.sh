#!/bin/sh
# start.sh IPA OUT [SECONDS]: does the virtual machine start? The IPA's own QEMU, marked as made for the simulator, in an iPhone simulator on a Mac with Apple's processor, with empty disks instead of HUAWEI's: its first program has to complain about them in its log. On a Mac with Intel's only the app up to there. OUT gets the logs, reports of crashes and a picture. GRAPHICS="0": only these kinds of graphics with our own engine, and each has to start.
set -e; cd "$(dirname "$0")/../.."; I=$1; O=$2; T=${3:-240}; ID=moe.n4tsu.droidmony.ios; W=build/ios/start; rm -rf "$W"; mkdir -p "$W" "$O"
SIMULATOR=1 sh ios/app.sh "$W/Droidmony.app"; unzip -qo "$I" -d "$W/ipa"; P=$W/ipa/Payload/Droidmony.app; A=$W/Droidmony.app; cp -R "$P/guest" "$A/"; mkdir -p "$A/Frameworks"; cp -R "$P"/Frameworks/*.framework "$A/Frameworks/"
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
D=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k for d in v if "Pro" in d["name"] and "iPhone" in d["name"]))'); xcrun simctl list devices | grep "$D"
xcrun simctl boot "$D" 2> /dev/null || true; xcrun simctl bootstatus "$D" -b > /dev/null; xcrun simctl install "$D" "$A"; C=$(xcrun simctl get_app_container "$D" $ID data); H="$C/Library/Application Support/HarmonyOS"; mkdir -p "$H"
for n in system chip_prod sys_prod vendor; do dd if=/dev/zero of="$H/$n.img" bs=1048576 count=4 2> /dev/null; done; echo test > "$H/firmware.txt"
xcrun simctl launch --stdout="$PWD/$W/out.txt" --stderr="$PWD/$W/out.txt" "$D" $ID -startNow YES -memory 2048 -cores 3; N=0; R=1; while [ $N -lt "$T" ]; do sleep 3; N=$((N + 3)); xcrun simctl spawn "$D" launchctl list | grep "$ID" > /dev/null || { echo "the app has ended after $N s"; break; }; if [ "$(uname -m)" = x86_64 ] && [ $N -ge 45 ] && grep -q 'loading' "$C/Documents/Logs/qemu.log" 2> /dev/null; then echo "the app holds; QEMU itself needs Apple's processor"; R=0; break; fi; if grep -q "the firmware's system can not be read" "$C/Documents/Logs/machine.log" 2> /dev/null; then R=0; break; fi; done
xcrun simctl io "$D" screenshot "$O/start.png" || true; cp "$C"/Documents/Logs/* "$O/" 2> /dev/null || true; ls -laR "$C/Library/Application Support" "$C/Documents" "$C/tmp"
if [ $R = 0 ] && [ "$(uname -m)" = arm64 ]; then # and Droidmony's own engine, which a simulator lets make its program without a debugger; with the graphics chip of the Mac
  E=0; for g in ${GRAPHICS:-0 1 2}; do xcrun simctl terminate "$D" $ID || true; sleep 2; rm -f "$C"/Documents/Logs/*; xcrun simctl launch "$D" $ID -startNow YES -memory 2048 -cores 3 -jitAnyway YES -graphics $g; N=0; X=no; while [ $N -lt 60 ]; do sleep 3; N=$((N + 3)); if grep -q "the firmware's system can not be read" "$C/Documents/Logs/machine.log" 2> /dev/null; then X=yes; break; fi; done
  mkdir -p "$O/own$g"; cp "$C"/Documents/Logs/* "$O/own$g/" || true; echo "== own engine, graphics $g: started: $X, $N s"; tail -n 25 "$O/own$g/qemu.log" | cut -c1-300; tail -n 12 "$O/own$g/machine.log" | cut -c1-200; [ $X = yes ] || E=1; done; [ -z "$GRAPHICS" ] || R=$E; fi
[ $R = 0 ] || { for i in 1 2 3 4 5 6 7 8 9 10 11 12; do ls ~/Library/Logs/DiagnosticReports/Droidmony*.ips > /dev/null 2>&1 && break; sleep 5; done; cp ~/Library/Logs/DiagnosticReports/Droidmony* "$O/" 2> /dev/null || true; cat "$W/out.txt"; xcrun simctl spawn "$D" log show --last 4m --style compact --predicate 'process == "Droidmony" OR eventMessage CONTAINS "droidmony"' > "$O/system.log" || true; grep -iE 'fault|fatal|crash|terminat|exit|kill|dyld|signature' "$O/system.log" | grep Droidmony | tail -n 12 | cut -c1-300; }
for f in "$O"/qemu.log "$O"/machine.log; do echo "== $f"; tail -n 60 "$f" || true; done; for f in "$O"/*.ips; do [ ! -e "$f" ] || { echo "== $f"; python3 - "$f" <<'P'
import json, sys
r = json.loads(open(sys.argv[1]).read().split('\n', 1)[1]); im = r['usedImages']; print(r.get('exception'), r.get('termination'), r.get('asi')); t = r['threads'][r.get('faultingThread', 0)]; print(t.get('name'), t.get('queue'))
for q in t['frames'][:40]: print(im[q['imageIndex']].get('name'), hex(q['imageOffset']), q.get('symbol'), q.get('symbolLocation'))
P
}; done; exit $R
