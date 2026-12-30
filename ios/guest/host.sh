#!/bin/sh
# host.sh: the first program of the virtual machine (host.cc, prepare.cc, screen.cc, phone.cc), static, output build/ios/host
#   LLVM_ROOT=a tree with Alpine's aarch64 packages (ios/guest/sysroot.sh)
set -e; cd "$(dirname "$0")/../.."; X=$(cd "${LLVM_ROOT:-build/ios/llvm}" && pwd); G=$(ls -d "$X"/usr/lib/gcc/aarch64-alpine-linux-musl/* | head -1); mkdir -p build/ios
clang++ -target aarch64-alpine-linux-musl --sysroot="$X" -stdlib=libstdc++ --gcc-install-dir="$G" -static -std=c++20 -O2 -march=armv8-a -Wall -Wno-unused -Wno-parentheses -Wno-missing-field-initializers -fno-exceptions -ffunction-sections -Wl,--gc-sections --ld-path="$(command -v ld.lld)" ios/guest/host.cc ios/guest/prepare.cc ios/guest/screen.cc ios/guest/phone.cc -o build/ios/host
llvm-strip build/ios/host; ls -la build/ios/host
