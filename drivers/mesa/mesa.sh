#!/bin/sh
# builds Mesa's drivers for HarmonyOS: Turnip (Vulkan for Adreno on /dev/kgsl-3d0), output build/vulkan.tu.so, and EGL with OpenGL ES on top of whatever Vulkan
# the system has (zink), output build/gles/*.so: HarmonyOS' web engine draws with nothing else, and Huawei's own driver only knows its own chip
#   MESA=GIT_CHECKOUT sh drivers/mesa/mesa.sh       (Mesa 26.3.0-devel, commit bffd91947efc1932da99aca69fc540d6d4201b0c)
# Needed: meson, ninja, bison, flex, python3 with mako and pyyaml, Rust's rust-lld, and the headers (tools/sysroot.sh)
set -e; cd "$(dirname "$0")"; H=$PWD; R=$(cd "$H/../.." && pwd); cd "$R"; . tools/env.sh; cd "$H"; S=$(cd "$SYSROOT" && pwd); W=${MESA_BUILD:-$(cd "$R" && mkdir -p build/mesa && cd build/mesa && pwd)}; COMMIT=bffd91947efc1932da99aca69fc540d6d4201b0c
OC=$(dirname "$LLD")/rust-objcopy; mkdir -p "$W/bin" "$W/lib"; ln -sf "$LLD" "$W/bin/ld.lld"; cp "$H/gnuar" "$W/bin/"; chmod 755 "$W/bin/gnuar"
CXXDIR=$(ls -d "$S"/include/c++/* | head -1); CXXARCH=$(dirname "$(ls -d "$CXXDIR"/*/bits/c++config.h | head -1)"); CXXARCH=$(dirname "$CXXARCH")
if [ ! -d "$W/mesa" ]; then [ -n "$MESA" ] || { echo "MESA= names a git checkout of Mesa"; exit 1; }; mkdir "$W/mesa.new"; git -C "$MESA" archive $COMMIT | tar -xf - -C "$W/mesa.new"; patch -s -p1 -d "$W/mesa.new" < "$H/mesa.patch"; mv "$W/mesa.new" "$W/mesa"; fi
C="'-nostdinc','-isystem','$S/cl','-isystem','$S/include','-mno-outline-atomics','-D_GNU_SOURCE','-Wno-everything','-DMSH_OHOS','-DVK_USE_PLATFORM_OHOS'"; X="'-nostdinc','-nostdinc++','-isystem','$CXXDIR','-isystem','$CXXARCH','-isystem','$S/cl','-isystem','$S/include','-mno-outline-atomics','-D_GNU_SOURCE','-Wno-everything','-DMSH_OHOS','-DVK_USE_PLATFORM_OHOS'"
L="'-nostdlib','--ld-path=$W/bin/ld.lld','-L$W/lib','-L$S/lib','-lcxxshim','-lcxxgl','-lc','-Wl,-z,max-page-size=16384','-Wl,--undefined-version','-Wl,--build-id=sha1','-Wl,--error-limit=0'"
cat > "$W/cross.ini" <<I
[binaries]
c = ['/usr/bin/clang','-target','aarch64-linux-musl']
cpp = ['/usr/bin/clang++','-target','aarch64-linux-musl']
ar = '$W/bin/gnuar'
strip = '$OC'
pkg-config = 'false'
[built-in options]
c_args = [$C]
cpp_args = [$X]
c_link_args = [$L]
cpp_link_args = [$L]
[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
I
# the few functions of the C++ library the driver needs, so that it depends on nothing but HarmonyOS' C library
for x in cxx:cxxshim cxx_gl:cxxgl; do clang++ -target aarch64-linux-musl -nostdinc -nostdinc++ -isystem "$CXXDIR" -isystem "$CXXARCH" -isystem "$S/cl" -isystem "$S/include" -mno-outline-atomics -O2 -fPIC -fno-exceptions -fno-rtti -fvisibility=hidden -std=c++20 -Wno-everything -D_GNU_SOURCE -c "$H/${x%:*}.cc" -o "$W/lib/${x%:*}.o"; "$W/bin/gnuar" csr "$W/lib/lib${x#*:}.a" "$W/lib/${x%:*}.o"; done
setup() { d=$1; shift; [ -f "$W/$d/build.ninja" ] || meson setup "$W/$d" "$W/mesa" --cross-file "$W/cross.ini" --wrap-mode=nodownload -Dbuildtype=release -Db_ndebug=true -Dplatforms= -Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl -Dopengl=false -Dglx=disabled -Dgbm=disabled -Dglvnd=disabled -Dllvm=disabled -Dshader-cache=enabled -Dshader-cache-max-size=256M -Dzstd=disabled -Dzlib=disabled -Dexpat=disabled -Dxmlconfig=disabled -Dlibunwind=disabled -Dvalgrind=disabled -Dbuild-tests=false -Dvideo-codecs= -Dtools= -Dvulkan-icd-dir=x "$@" > "$W/setup.log" 2>&1 || { tail -5 "$W/setup.log"; exit 1; }; }
make() { d=$1; shift; ninja -C "$W/$d" "$@" > "$W/link.log" 2>&1 || { grep -E 'error|FAILED' "$W/link.log" | head; exit 1; }; }
O=$R/build; mkdir -p "$O/gles"
if [ "$1" != gles ]; then setup out -Dgallium-drivers= -Dgles1=disabled -Dgles2=disabled -Degl=disabled; make out src/freedreno/vulkan/libvulkan_freedreno.so; cp "$W/out/src/freedreno/vulkan/libvulkan_freedreno.so" "$O/vulkan.tu.so"; fi
if [ "$1" != vulkan ]; then setup outgl -Dgallium-drivers=zink -Dgles1=enabled -Dgles2=enabled -Degl=enabled; G=src/gallium/targets/dri/libgallium-26.3.0-devel.so; A=src/mesa/glapi; make outgl src/egl/libEGL.so.1.0.0 $G $A/es1api/libGLESv1_CM.so.1.1.0 $A/es2api/libGLESv2.so.2.0.0
  # the names that HarmonyOS' own libEGL.so loads its driver by; ES 3 is the same library as ES 2
  for x in src/egl/libEGL.so.1.0.0:libEGL_impl $A/es1api/libGLESv1_CM.so.1.1.0:libGLESv1_impl $A/es2api/libGLESv2.so.2.0.0:libGLESv2_impl $A/es2api/libGLESv2.so.2.0.0:libGLESv3_impl $G:libgallium-26.3.0-devel; do DYLD_LIBRARY_PATH=${OC%/lib/rustlib*}/lib LD_LIBRARY_PATH=${OC%/lib/rustlib*}/lib "$OC" --strip-unneeded "$W/outgl/${x%:*}" "$O/gles/${x#*:}.so"; done; fi
for x in "$O/vulkan.tu.so" "$O"/gles/lib*impl.so "$O"/gles/libgallium*; do [ ! -e "$x" ] || ls -la "$x"; done
