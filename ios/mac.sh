#!/bin/sh
# mac.sh: the unsigned IPA, made on a Mac of one's own (Intel or Apple's chip) instead of GitHub's. Needs Xcode; nothing is installed, everything lies in build/ios/mac.
#   sh ios/mac.sh
# Only the app and the engine are compiled. What needs Linux to be made (the kernel, HarmonyOS' drivers) and UTM's libraries come out of a release: a change to drivers/ or to the kernel is not in the IPA. The machine's first program lies here ready made (ios/guest/made.sh).
set -e; cd "$(dirname "$0")/.."; REL=0.2.2; SUM=6f661e253938264f0d902bb93773d95bff657efd4fbf1f3d886f00667fd10eed
[ "$(uname)" = Darwin ] || { echo "This needs a Mac."; exit 1; }
[ -n "$DEVELOPER_DIR" ] || [ ! -d /Applications/Xcode.app ] || export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun -sdk iphoneos --show-sdk-version > /dev/null 2>&1 || { echo "Xcode is missing, or its licence is not accepted yet: install it from the App Store, then: sudo xcodebuild -license accept"; exit 1; }
echo "iOS SDK $(xcrun -sdk iphoneos --show-sdk-version)"; W=build/ios/mac; A=$W/old/Payload/Droidmony.app; mkdir -p "$W"
good() { [ -f "$W/release.ipa" ] && echo "$SUM  $W/release.ipa" | shasum -a 256 -c - > /dev/null 2>&1; }
good || { echo "Downloading $REL (81 MB)"; curl -fL --retry 5 -o "$W/release.ipa" "https://github.com/ZONGRUICHD-Rd/Droidmony/releases/download/ios-v$REL/Droidmony-iOS-$REL-unsigned.ipa"; good || { echo "The download is not what it should be."; exit 1; }; }
sh ios/guest/made.sh check; rm -rf "$W/old" "$W/engine/SE"; mkdir -p "$W/old" "$W/engine/SE"; unzip -qo "$W/release.ipa" -d "$W/old"; for f in "$A"/Frameworks/*.framework; do case $f in */machine.framework) ;; *) mv "$f" "$W/engine/SE/";; esac; done; cp ios/guest/made/initrd "$A/guest/initrd"; python3 ios/tools/clock.py "$A/guest/kernel"
P=$(cat ios/engine/*.patch ios/engine/engine.sh | shasum -a 256); [ "$P" = "$(cat "$W/patches" 2> /dev/null)" ] || rm -rf "$W/engine/OWN"; echo "$P" > "$W/patches" # sources that were patched otherwise are fetched anew
echo "The engine (some minutes)"; sh ios/engine/engine.sh "$W/engine/OWN" ios > "$W/engine.log" 2>&1 || { tail -n 40 "$W/engine.log"; echo "The engine was not made; all of it: $W/engine.log"; exit 1; }
V=$(cat ios/VERSION); O=build/Droidmony-iOS-$V-unsigned.ipa; echo "The app"; ENGINE=$W/engine GUEST=$A/guest KEYMAPS=$A/guest/qemu/keymaps BUILD=$(($(date +%s) / 60)) sh ios/app.sh "$O" "$V"
python3 ios/tools/check.py "$O"; shasum -a 256 "$O"; echo "Done: $PWD/$O"
