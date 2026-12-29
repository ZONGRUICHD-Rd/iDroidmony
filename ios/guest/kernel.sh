#!/bin/sh
# kernel.sh: the kernel of the virtual machine: Linux with a clock that can run slower (ios/guest/slow.c), ios/guest/kernel.config over allnoconfig. Output build/ios/Image
set -e; cd "$(dirname "$0")/../.."; V=6.12.123; SUM=392e4f76ff9c70efabf4dc6d35ed340934b8b8c58e1c02fe8e19c53d842d37d5; W=build/ios/linux; mkdir -p build/ios; T=build/ios/linux-$V.tar.xz
[ -f "$T" ] || curl -sSfL --retry 5 -o "$T" "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$V.tar.xz"; echo "$SUM  $T" | sha256sum -c -; [ -d "$W" ] || { mkdir "$W"; tar -xf "$T" --strip-components 1 -C "$W"; }
cp ios/guest/kernel.config "$W/fragment"; cp ios/guest/slow.c "$W/kernel/time/"; cd "$W"
grep -q slow.o kernel/time/Makefile || echo 'obj-y += slow.o' >> kernel/time/Makefile; sed -i 'N;s/^void __init\nsched_clock_register/void\nsched_clock_register/;P;D' kernel/time/sched_clock.c
export ARCH=arm64 LLVM=1 KBUILD_BUILD_USER=droidmony KBUILD_BUILD_HOST=github KBUILD_BUILD_TIMESTAMP=@0
KCONFIG_ALLCONFIG=fragment make -s allnoconfig; for l in $(grep '^CONFIG_.*=y' fragment); do grep -qx "$l" .config || { echo "not set: $l"; exit 1; }; done
make -s -j"$(nproc)" Image; cp arch/arm64/boot/Image ../Image; ls -la ../Image
