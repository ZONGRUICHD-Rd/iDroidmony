#!/bin/sh
# simulator.sh APP OUT: starts the app in an iPhone simulator, in English and Chinese, and takes pictures; fails if it does not stay open
set -e; A=$1; O=$2; ID=moe.n4tsu.droidmony.ios; mkdir -p "$O"; D=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k for d in v if "Pro" in d["name"] and "iPhone" in d["name"]))')
xcrun simctl boot "$D" 2> /dev/null || true; xcrun simctl bootstatus "$D" -b > /dev/null; xcrun simctl install "$D" "$A"
for l in en zh-Hans; do xcrun simctl launch --terminate-running-process "$D" $ID -AppleLanguages "($l)" || { xcrun simctl spawn "$D" log show --last 2m --style compact --predicate 'eventMessage CONTAINS "droidmony"' | tail -40; exit 1; }; sleep 12; xcrun simctl io "$D" screenshot "$O/$l.png"; xcrun simctl spawn "$D" launchctl list | grep "$ID" > /dev/null || { echo "the app has ended ($l)"; exit 1; }; done
