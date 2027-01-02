#!/bin/bash
# vphone.sh setup|create|start|fetch|build|app|do|stop|state|remove: a virtual iPhone on our own Mac (https://github.com/Lakr233/vphone-cli, MIT), to try the app with the Mac's graphics chip: unlike the simulator it draws HarmonyOS with Metal, and JIT is made ready by a debugger as on a phone. Needs no administrator and changes no setting of the Mac.
# Everything lies in ~/vphone-tool and ~/.vphone; "remove" takes both away.
set -euo pipefail; [ -z "${NAME:-}" ] || printf %s "$NAME" | grep -qxE "[a-z0-9.-]+"
V=3.6.1 SUM=8f9df7c6841af87eca709a245805c44873adc7d8028f45b21c89273894e56feb T=$HOME/vphone-tool N=droidmony C=$HOME/vphone-tool/VPhone.bundle/Contents/MacOS/vphone-cli
room() { df -g "$HOME" | awk 'NR == 2 { print $4 }'; }
case ${1:-} in
setup)
  echo "free: $(room) GB; session: $(launchctl managername)"; mkdir -p "$T"
  if [ ! -x "$C" ] || [ "$(cat "$T/version" 2> /dev/null)" != $V ]; then
    rm -rf "$T/new"; mkdir "$T/new"; curl -fsSL --retry 5 --retry-all-errors -o "$T/new/v.zip" "https://github.com/Lakr233/vphone-cli/releases/download/$V/VPhone-$V.zip"; echo "$SUM  $T/new/v.zip" | shasum -a 256 -c -
    ditto -x -k "$T/new/v.zip" "$T/new"; B=$(find "$T/new" -maxdepth 3 -name VPhone.bundle -type d | head -1); [ -n "$B" ]; rm -rf "$T/VPhone.bundle"; mv "$B" "$T/"; rm -rf "$T/new"; echo $V > "$T/version"; fi
  ls "$T/VPhone.bundle/Contents/MacOS"; "$C" host preflight; "$C" fw catalog | grep -E "iPhone17,3|27\.3" | head -12; "$C" vm create --help | head -60 ;;
create)
  [ "$(room)" -ge 55 ] || { echo "only $(room) GB free"; exit 1; }
  (while sleep 60; do echo "… $(date +%T), $(room) GB free"; [ "$(room)" -ge 8 ] || { echo "the Mac's disk is nearly full: given up"; pkill -P $$ -f vphone-cli; exit 1; }; done) & W=$!; trap 'kill $W 2> /dev/null || true' EXIT
  "$C" vm create $N --iphone-version 27.3.1 --cpu 8 --memory 8192; echo "free: $(room) GB"; du -sh ~/.vphone/* 2> /dev/null || true ;;
start) "$C" vm config $N --clear-forwards; "$C" vm config $N --forward tcp:18222:18222 # the debugger of vphone.py, for this Mac only
  "$C" vm launch $N --detach --timeout 400 ;;
fetch) # HarmonyOS into it from HUAWEI's server, about 7 GB, or with NAME=pc that of a computer, 12 GB. The app has to be there already
  python3 ios/tools/vphone.py fetch build/vphone-out $([ "${NAME:-}" != pc ] || echo pc) ;;
build) # this version, kept as "now" for app
  sh ios/tools/moved.sh
  for x in /Applications/Xcode.app /Applications/Xcode-beta.app; do [ ! -d "$x" ] || { export DEVELOPER_DIR="$x/Contents/Developer"; break; }; done; rm -f build/*.ipa; sh ios/mac.sh > build/mac.log 2>&1 || { tail -40 build/mac.log; exit 1; }; tail -3 build/mac.log; G=$(find "$PWD/build" -name guest.erofs | head -1); sh ios/test/spare.sh ${G:+"$G"}; mkdir -p "$T/ipa"; mv build/*.ipa "$T/ipa/${NAME:-now}.ipa"; ls -la "$T/ipa" ;;
app) # NAME: a release such as v0.2.2, or one that build has kept
  I=$T/ipa/${NAME:=v0.2.2}.ipa; mkdir -p "$T/ipa"; [ -f "$I" ] || { for n in iOSmony iDroidmony; do # the name up to 0.2.3 test 2
    curl -fsSL --retry 5 -o "$I.part" "https://github.com/ZONGRUICHD-Rd/iOSmony/releases/download/$NAME/$n-${NAME#v}-unsigned.ipa" && break; done; mv "$I.part" "$I"; }
  echo "######## $NAME"; python3 ios/tools/vphone.py "$I" build/vphone-out ${SWITCHES:-}; [ -z "${STEPS:-}" ] || python3 ios/tools/vphone.py do build/vphone-out "$STEPS" ;;
do) python3 ios/tools/vphone.py do build/vphone-out "$STEPS" ;; # steps in the app that runs
stop) "$C" vm stop $N ;;
state) "$C" vm list || true; echo "free: $(room) GB"; du -sh ~/.vphone/* 2> /dev/null || true ;;
remove) "$C" vm stop $N || true; rm -rf "$HOME/.vphone" "$T"; echo "free: $(room) GB" ;;
*) sed -n 2,3p "$0"; exit 1 ;;
esac
