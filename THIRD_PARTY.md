# Work of others

Droidmony itself is under the [AGPL-3.0](LICENSE). What is listed here keeps its own licence, and so do the changes to it: `chip/msh.patch` is Apache 2.0, `drivers/mesa/mesa.patch` MIT.

The app shows the full list with all texts under Settings › Licenses, from `app/src/main/assets/licenses/`.

| What | Where | Licence |
|---|---|---|
| OpenHarmony: interface headers of the audio driver | `drivers/audio/audio_vdi/` | Apache 2.0, Copyright (c) Huawei Device Co., Ltd. |
| OpenHarmony: HUKS, PIN and user authentication drivers. Fetched when building, changed by `chip/msh.patch`; the results are in the app | `chip/` | Apache 2.0 |
| OpenHarmony: HDF's `hdi-gen` and the bounds checking functions, fetched when building; a tool and headers for the row above | `chip/gen.sh` | BSD 3-Clause; Mulan PSL v2 |
| LLVM's libc++ 15.0.7, headers, fetched when building | `chip/fetch.sh` | Apache 2.0 with LLVM exceptions |
| Mesa 26.3.0-devel (Turnip, zink, EGL). Built from a checkout, changed by `drivers/mesa/mesa.patch`; the results are in the app | `drivers/mesa/` | MIT; some files BSD, Boost or CC0: `app/src/main/assets/licenses/mesa.txt` |
| Material Symbols, the icons | `app/src/main/res/drawable/` | Apache 2.0, Google |
| The Android robot, changed: the app's icon | `app/src/main/res/drawable/front.xml`, `docs/header.svg`, `docs/social.svg` and `.png` | CC BY 3.0, Google |
| HarmonyOS Sans, the lettering in the header and the preview (outlines; the font itself is not included) | `docs/header.svg`, `docs/social.svg` and `.png` | HarmonyOS Sans Fonts License Agreement, Huawei Device Co., Ltd. |
| Headers of musl, Linux (Adreno's driver among them), Vulkan, GCC's libstdc++, zlib and zstd | `tools/sysroot.sh` | MIT; GPL 2.0 with the syscall note; Apache 2.0; GPL 3.0 with the runtime library exception; Zlib; BSD 3-Clause |
| iOS: QEMU 10 with its libraries (glib, pixman, libslirp and others), taken as it is from the release of [UTM 5.0.3](https://github.com/utmapp/UTM/releases/tag/v5.0.3); the sources and the script that builds them are there | `ios/app.sh`, `ios/tools/engine.py` | GPL 2.0 (QEMU), LGPL 2.1 and others; UTM: Apache 2.0 |
| iOS: [WindowsiOS](https://github.com/ammaarreshi/WindowsiOS) (commit `0071d69`), made from [Henge](https://github.com/Leviidev/Henge), with Henge's own later work on speed up to its commit `3fcc6f2` (in `ios/engine/engine.patch`): the engine that translates the machine's program, and most of its devices, fetched when building; the board, the graphics card, the disks and the ports beside it are Droidmony's | `ios/engine/engine.sh` | GPL 2.0 or later |
| iOS: the Venus part of [virglrenderer](https://gitlab.freedesktop.org/virgl/virglrenderer) as [UTM keeps it](https://github.com/utmapp/virglrenderer) (commit `dd0652b`), fetched when building and changed by `ios/engine/venus.patch`; in the machine Mesa's Venus driver with [venus-protocol](https://gitlab.freedesktop.org/virgl/venus-protocol) 1.1.3 | `ios/engine/venus.c`, `ios/guest/venus.sh` | MIT |
| iOS: the Vulkan drivers [MoltenVK](https://github.com/KhronosGroup/MoltenVK) and [KosmicKrisp](https://docs.mesa3d.org/drivers/kosmickrisp.html) (Mesa), with zstd, taken as they are from the release of [UTM 5.0.9-2](https://github.com/utmapp/UTM/releases/tag/v5.0.9-2) | `ios/app.sh`, `ios/tools/engine.py` | Apache 2.0; MIT; BSD |
| iOS: Linux 6.12.123, fetched when building, with one file added (`ios/guest/slow.c`); [kernel.org](https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.12.123.tar.xz) has the source, `ios/guest/kernel.config` what is switched on | `ios/guest/kernel.sh` | GPL 2.0 |
| iOS: BusyBox and LLVM (inside Mesa's software renderer), built from or taken out of Alpine Linux 3.25's [packages](https://gitlab.alpinelinux.org/alpine/aports) | `ios/guest/sysroot.sh` | GPL 2.0; Apache 2.0 with LLVM exceptions |
| Jetpack Compose, AndroidX, Kotlin and what they bring | Gradle | Apache 2.0 |
| Gradle Wrapper | `gradle/wrapper/` | Apache 2.0 |

Nothing in this repository comes from a HUAWEI firmware.
