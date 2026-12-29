#!/bin/sh
# app.sh OUT [VERSION]: the app for iPhone and iPad as an IPA nobody has signed: whoever installs it signs it (SideStore, AltStore, Sideloadly...). Needs macOS with Xcode's command line tools.
#   ENGINE=folder with SE/ and JIT/ (ios/tools/engine.py), GUEST=folder of ios/guest/image.sh, KEYMAPS=folder with en-us
#   SIMULATOR=1: for the simulator, without the engines (they are for the phone only), to see that the app starts
set -e; cd "$(dirname "$0")/.."; O=$1; V=${2:-0.1.0}; W=build/ios/app; A=$W/Payload/Droidmony.app; rm -rf "$W"; mkdir -p "$A/guest/qemu/keymaps" "$A/Frameworks" "$(dirname "$O")"; MIN=16.0
if [ -n "$SIMULATOR" ]; then SDK=iphonesimulator; T="$(uname -m)-apple-ios$MIN-simulator"; else SDK=iphoneos; T=arm64-apple-ios$MIN; fi
xcrun -sdk $SDK swiftc -target "$T" -swift-version 5 -O -whole-module-optimization -parse-as-library -module-name Droidmony -Xlinker -rpath -Xlinker @executable_path/Frameworks ios/App/*.swift -o "$A/Droidmony"; xcrun strip -x "$A/Droidmony"
sed "s/@VERSION@/$V/;s/@BUILD@/${BUILD:-1}/;s/@MIN@/$MIN/" ios/App/Info.plist > "$A/Info.plist"; [ -z "$SIMULATOR" ] || { plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$A/Info.plist"; plutil -remove UIRequiredDeviceCapabilities "$A/Info.plist"; }; plutil -convert binary1 "$A/Info.plist"; printf 'APPL????' > "$A/PkgInfo"
for i in 60x60@2x:120 60x60@3x:180 76x76@2x~ipad:152 83.5x83.5@2x~ipad:167; do sips -z ${i#*:} ${i#*:} ios/App/icon.png --out "$A/AppIcon${i%:*}.png" > /dev/null; done
if [ -n "$GUEST" ]; then for f in kernel initrd guest.erofs data.sparse; do cp "$GUEST/$f" "$A/guest/$f"; done; chmod 644 "$A"/guest/*.* "$A/guest/kernel" "$A/guest/initrd"; fi
if [ -n "$ENGINE" ]; then cp "$KEYMAPS/en-us" "$A/guest/qemu/keymaps/"; cp -R "$ENGINE"/SE/*.framework "$A/Frameworks/"
  # the other QEMU, for phones where a debugger allows JIT, beside it under another name; the libraries are the same
  if [ -d "$ENGINE/JIT" ]; then for f in "$ENGINE"/JIT/*.framework; do n=$(basename "$f" .framework); if [ "$n" = qemu-aarch64-softmmu ]; then N=$n-jit; J=$A/Frameworks/$N.framework; cp -R "$f" "$J"; mv "$J/$n" "$J/$N"; plutil -replace CFBundleExecutable -string $N "$J/Info.plist"; plutil -replace CFBundleIdentifier -string com.utmapp.$N "$J/Info.plist"; elif [ ! -d "$A/Frameworks/$n.framework" ]; then cp -R "$f" "$A/Frameworks/"; fi; done; fi; fi
cp LICENSE THIRD_PARTY.md ios/App/jit.js "$A/"
# no certificate, but the wishes to iOS (more memory) are written into the program, where the tools that sign look for them
for f in "$A"/Frameworks/*.framework; do [ ! -d "$f" ] || codesign --force -s - "$f" 2> /dev/null; done; if [ -n "$SIMULATOR" ]; then codesign --force -s - "$A"; else codesign --force -s - --entitlements ios/App/entitlements.plist "$A" 2> /dev/null; fi
if [ -n "$SIMULATOR" ]; then rm -rf "$O"; cp -R "$A" "$O"; else rm -f "$O"; O=$(cd "$(dirname "$O")" && pwd)/$(basename "$O"); (cd "$W" && zip -qry -9 "$O" Payload); fi; du -sh "$O"
