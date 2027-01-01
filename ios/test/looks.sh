#!/bin/sh
# looks.sh OUT [PAGE…]: pictures of the app's pages in an iPhone simulator on a Mac: Chinese and light, English and dark. Nothing of HarmonyOS is needed.
set -e; cd "$(dirname "$0")/../.."; O=$1; shift; [ $# -gt 0 ] || set -- welcome fetching welcome2 home ultimate container guide2 guide3 ready settings expert device storage about boxes memory install apps logs shell starting failed ended running panel; W=$PWD/build/ios/looks; ID=moe.n4tsu.droidmony.looks; rm -rf "$W" "$O"; mkdir -p "$W/src" "$O"
SIMULATOR=1 sh ios/app.sh "$W/Looks.app" > "$W/app.txt" 2>&1 || { cat "$W/app.txt"; exit 1; }; grep -v '^[0-9. ]*M' "$W/app.txt" | tail -n 40; ls "$W/Looks.app" | head -20 # the app as it is, and for the pictures another program in it
for f in ios/App/*.swift; do sed 's/^@main struct DroidmonyApp/struct DroidmonyApp/' "$f" > "$W/src/${f##*/}"; done; cp ios/test/looks.swift "$W/src/"
xcrun -sdk iphonesimulator swiftc -target "$(uname -m)-apple-ios16.0-simulator" -swift-version 5 -Onone -parse-as-library -import-objc-header ios/engine/board.h -module-name Droidmony "$W"/src/*.swift -o "$W/Looks.app/Droidmony"
plutil -replace CFBundleIdentifier -string $ID "$W/Looks.app/Info.plist"; codesign --force -s - "$W/Looks.app"
D=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k for d in v if "Pro" in d["name"] and "iPhone" in d["name"]))')
trap 'xcrun simctl uninstall "$D" $ID; xcrun simctl ui "$D" appearance light; xcrun simctl shutdown "$D"' EXIT; xcrun simctl boot "$D" 2> /dev/null || true; xcrun simctl bootstatus "$D" -b > /dev/null; xcrun simctl uninstall "$D" $ID 2> /dev/null || true; xcrun simctl install "$D" "$W/Looks.app"
E=$(xcrun simctl get_app_container "$D" $ID app)/Frameworks/machine.framework; mkdir -p "$E"; echo none > "$E/machine" # so that the app believes it has an engine
for look in light dark; do xcrun simctl ui "$D" appearance $look; [ $look = light ] && L=zh-Hans || L=en
  for p in "$@"; do SIMCTL_CHILD_PAGE=$p xcrun simctl launch --terminate-running-process "$D" $ID -AppleLanguages "($L)" > /dev/null; sleep 2.5; xcrun simctl io "$D" screenshot "$W/s.png" > /dev/null 2>&1; sips -Z 1100 "$W/s.png" --out "$O/$look-$p.png" > /dev/null; done
  xcrun simctl terminate "$D" $ID || true; sleep 2; xcrun simctl io "$D" screenshot "$W/s.png" > /dev/null 2>&1; sips -Z 1100 "$W/s.png" --out "$O/$look-icon.png" > /dev/null; done
rm -rf "$W"; ls "$O" | wc -l
