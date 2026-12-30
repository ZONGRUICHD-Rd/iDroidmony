#!/bin/sh
# files.sh OUT: Droidmony's runtime and drivers as they are in this repository, for the machine's first file system (ios/tools/initrd.py), where they lie over those of the release that ios/mac.sh takes (/g):
#   OUT/msh, OUT/files/numbers (for ios/guest/prepare.cc), OUT/files/PART/...
# Before it: runtime/build.sh and NO_VULKAN=1 drivers/build.sh. Clang, LLVM's linker and the headers (tools/sysroot.sh) are enough for both, on any system.
set -e; cd "$(dirname "$0")/../.."; X=$1; V=$X/files/vendor; rm -rf "$X"; mkdir -p "$V/bin" "$V/etc" "$V/lib64" "$X/files/numbers" "$X/files/system/lib64/platformsdk" "$X/files/system/lib64/ndk"
cp build/msh "$X/msh"; cp build/msh.entry "$X/files/numbers/entry"; cp runtime/calls.h "$X/files/numbers/calls"; cp build/hdfload build/msh_zone build/msh_follow "$V/bin/"
cp -R build/vendor/lib64/. "$V/lib64/"; rm -f "$V/lib64/passthrough/vulkan.msh.so"; cp overlay/vendor_etc/* "$V/etc/"; cp build/libmsh_rotation.z.so "$X/files/system/lib64/platformsdk/"; cp build/libteec.so "$X/files/system/lib64/ndk/"
for f in $(find "$X" -type f); do case $f in */msh|*.so|*/bin/*) ${STRIP:-llvm-strip} "$f" 2> /dev/null || true;; esac; done; find "$X" -type f | wc -l
