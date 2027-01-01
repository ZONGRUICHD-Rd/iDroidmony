#!/bin/sh
# jit.sh: ios/App/jit.js against Apple's debugserver, on a Mac with Apple's processor (Node and Xcode needed). A small program asks for memory as QEMU does; a second one falls before, and must not hang.
set -e; cd "$(dirname "$0")/../.."; W=build/ios/jit; mkdir -p $W; D=$(xcode-select -p)/../SharedFrameworks/LLDB.framework/Versions/A/Resources/debugserver; [ -x "$D" ] || D=$(find "$(xcode-select -p)/.." /Library/Developer -name debugserver -type f 2> /dev/null | head -1)
cc -O1 -o $W/jit ios/test/jit.c; printf '<plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>' > $W/e.plist; codesign --force -s - --entitlements $W/e.plist $W/jit; RIGHTS=; DevToolsSecurity -status 2>&1 | grep -q enabled || { RIGHTS=sudo; sudo DevToolsSecurity -enable > /dev/null; } # on a Mac of one's own whose developer mode is on, nothing needs more rights
try() { # NAME ARGS...
  N=$1; shift; rm -f $W/in; mkfifo $W/in; $W/jit "$@" < $W/in > $W/$N.txt 2>&1 & P=$!; exec 3> $W/in; sleep 1; $RIGHTS "$D" 127.0.0.1:4711 > $W/$N-server.txt 2>&1 & sleep 1
  node ios/test/jit.mjs ios/App/jit.js 4711 $P > $W/$N-script.txt 2>&1 & S=$!; sleep 3; echo >&3; I=0; while kill -0 $S 2> /dev/null && [ $I -lt 60 ]; do sleep 1; I=$((I + 1)); done; sleep 1; R=0; kill -0 $P 2> /dev/null && { echo "still there"; kill -9 $P; } || true; wait $P || R=$?; exec 3>&-; $RIGHTS pkill -f "debugserver 127.0.0.1:4711" || true
  echo "== $N: ended with $R after $I s"; cat $W/$N.txt $W/$N-script.txt; tail -n 5 $W/$N-server.txt; }
try good 256; [ $R = 0 ]; grep -q 'prepared 16384 of 16384' $W/good.txt; grep -q 'signal 30' $W/good.txt
try bad 16 fall; [ $R = 139 ]; grep -q 'not ours: exception 1' $W/bad-script.txt
