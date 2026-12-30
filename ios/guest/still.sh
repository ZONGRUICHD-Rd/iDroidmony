#!/bin/sh
# still.sh TREE: takes the shared libraries out of the tree that sysroot.sh has made, so that everything is linked in, and puts drm.c in libdrm's place
set -e; X=$1; H=$(cd "$(dirname "$0")" && pwd); for l in z zstd xml2 lzma drm; do rm -f "$X"/usr/lib/lib$l.so*; done
clang -target aarch64-alpine-linux-musl --sysroot="$X" -I"$X/usr/include/libdrm" -O2 -fPIC -Wall -c "$H/drm.c" -o "$X/drm.o"; rm -f "$X/usr/lib/libdrm.a"; llvm-ar rcs "$X/usr/lib/libdrm.a" "$X/drm.o"; rm "$X/drm.o"
