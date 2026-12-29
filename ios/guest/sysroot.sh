#!/bin/sh
# sysroot.sh: a tree with Alpine Linux' packages for aarch64 in build/ios/llvm: the C and C++ libraries and LLVM, all static, for the first program of the virtual machine and its Vulkan driver; and build/ios/busybox. Needs Docker. Once is enough.
set -e; cd "$(dirname "$0")/../.."; O=build/ios/llvm; [ ! -e "$O/usr" ] || { echo "$O is there already"; exit 0; }; mkdir -p "$O"
docker run --rm -v "$(cd "$O" && pwd):/out" alpine:3.25 sh -c 'mkdir -p /out/etc/apk; cp /etc/apk/repositories /out/etc/apk/; cp -r /etc/apk/keys /out/etc/apk/
  apk add --root /out --initdb --arch aarch64 --no-scripts --no-cache --allow-untrusted llvm21-static llvm21-dev libstdc++-dev gcc musl-dev linux-headers zlib-dev zlib-static zstd-dev zstd-static libdrm-dev elfutils-dev libxml2-static busybox-static > /dev/null; chown -R '"$(id -u):$(id -g)"' /out'
sh ios/guest/still.sh "$O"; cp "$O/bin/busybox.static" build/ios/busybox; ls build/ios
