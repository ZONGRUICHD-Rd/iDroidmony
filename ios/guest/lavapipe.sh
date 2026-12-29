#!/bin/sh
# lavapipe.sh: the Vulkan driver of the virtual machine: Mesa's lavapipe, which draws with the processor, for HarmonyOS' C library. Output build/ios/vulkan.tu.so; it takes the place Turnip has on a phone with an Adreno.
#   LLVM_ROOT=a tree with Alpine's aarch64 packages (ios/guest/sysroot.sh)   MESA=GIT_CHECKOUT sh ios/guest/lavapipe.sh
# LLVM and the C++ library are linked into it, so that it depends on nothing but the C library.
set -e; cd "$(dirname "$0")/../.."; . tools/env.sh; R=$PWD; W=$R/build/ios/lavapipe; X=$(cd "${LLVM_ROOT:-build/ios/llvm}" && pwd); COMMIT=$(sed -n 's/.*COMMIT=\([0-9a-f]\{40\}\).*/\1/p' drivers/mesa/mesa.sh); mkdir -p "$W/bin"
if [ ! -d "$W/mesa" ]; then [ -n "$MESA" ] || { echo "MESA= names a git checkout of Mesa"; exit 1; }; rm -rf "$W/mesa.new"; mkdir "$W/mesa.new"; git -C "$MESA" archive "$COMMIT" | tar -xf - -C "$W/mesa.new"; patch -s -p1 -d "$W/mesa.new" < drivers/mesa/mesa.patch; [ ! -s ios/guest/lavapipe.patch ] || patch -s -p1 -d "$W/mesa.new" < ios/guest/lavapipe.patch; mv "$W/mesa.new" "$W/mesa"; fi
LC=$(ls "$X"/usr/lib/llvm*/bin/llvm-config | head -1); GCC=$(ls -d "$X"/usr/lib/gcc/aarch64-alpine-linux-musl/* | head -1); CXXI=$(ls -d "$X"/usr/include/c++/* | head -1)
printf '#!/bin/sh\nexec qemu-aarch64-static -L %s %s "$@"\n' "$X" "$LC" > "$W/bin/llvm-config"; printf '#!/bin/sh\nPKG_CONFIG_LIBDIR=%s/usr/lib/pkgconfig:%s/usr/share/pkgconfig PKG_CONFIG_SYSROOT_DIR=%s exec pkg-config "$@"\n' "$X" "$X" "$X" > "$W/bin/pkg-config"; chmod 755 "$W/bin/llvm-config" "$W/bin/pkg-config"
F="'-mno-outline-atomics','-D_GNU_SOURCE','-Wno-everything','-DMSH_OHOS','-ffunction-sections','-fdata-sections'"
L="'--ld-path=$(command -v ld.lld)','-L$GCC','-L$X/usr/lib','-static-libstdc++','-static-libgcc','-Wl,-z,max-page-size=16384','-Wl,--undefined-version','-Wl,--gc-sections','-Wl,-Bsymbolic'"
cat > "$W/cross.ini" <<I
[binaries]
c = ['clang','-target','aarch64-alpine-linux-musl','--sysroot=$X']
cpp = ['clang++','-target','aarch64-alpine-linux-musl','--sysroot=$X','-stdlib=libstdc++']
ar = 'llvm-ar'
strip = 'llvm-strip'
pkg-config = '$W/bin/pkg-config'
llvm-config = '$W/bin/llvm-config'
[built-in options]
c_args = [$F]
cpp_args = [$F]
c_link_args = [$L]
cpp_link_args = [$L]
[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
I
[ -f "$W/out/build.ninja" ] || meson setup "$W/out" "$W/mesa" --cross-file "$W/cross.ini" --wrap-mode=nodownload -Dbuildtype=release -Db_ndebug=true -Dplatforms= -Dvulkan-drivers=swrast -Dgallium-drivers=llvmpipe -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Degl=disabled -Dglx=disabled -Dgbm=disabled -Dglvnd=disabled -Dllvm=enabled -Dshared-llvm=disabled -Dshader-cache=enabled -Dshader-cache-max-size=256M -Dzstd=disabled -Dzlib=disabled -Dexpat=disabled -Dxmlconfig=disabled -Dlibunwind=disabled -Dvalgrind=disabled -Dbuild-tests=false -Dvideo-codecs= -Dtools= -Dvulkan-icd-dir=x "$@" > "$W/setup.log" 2>&1 || { tail -20 "$W/setup.log"; exit 1; }
ninja -C "$W/out" src/gallium/targets/lavapipe/libvulkan_lvp.so > "$W/link.log" 2>&1 || { grep -E 'error|FAILED|undefined' "$W/link.log" | head -20; exit 1; }
llvm-strip --strip-unneeded -o build/ios/vulkan.tu.so "$W/out/src/gallium/targets/lavapipe/libvulkan_lvp.so"; ls -la build/ios/vulkan.tu.so
