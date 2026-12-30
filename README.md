<p align="center"><img src="ios/App/icon.png" alt="" width="120"></p>
<h1 align="center">iDroidmony</h1>
<p align="center">HarmonyOS 7 on an iPhone, in an app. By <a href="https://github.com/ZONGRUICHD-Rd">ZONGRUICHD-Rd</a>.</p>
<p align="center"><a href="../../releases">Download</a> · <a href="docs/ios.md">Guide</a> · <a href="#building">Build</a> · <a href="#built-on">Built on</a> · <a href="README.zh.md">简体中文</a></p>

---

iDroidmony starts HUAWEI's own HarmonyOS 7, the one of the Pura 70 Pro+, on an iPhone. iOS has no Linux kernel and lets no app start other programs, so the app brings a small Linux in a virtual machine along and runs HarmonyOS in it.

> **An early version.** It has reached HarmonyOS' desktop on one phone: an iPhone 18 Pro with iOS 27.3, in LiveContainer-Ultimate, with JIT. Opening apps still stutters. No other model has been tried.

## What it does

- **An engine for JIT.** iPhone and HarmonyOS have the same kind of processor, so most instructions are taken over as they are.
- **Drawing with the phone's GPU**, as a trial: HarmonyOS' Vulkan goes to Metal through MoltenVK or KosmicKrisp.
- **The firmware from HUAWEI's server**, fetched and prepared by the app itself. None of it is in this repository.
- **JIT with one button**, by StikDebug or the one inside LiveContainer-Ultimate.
- **Touch, on-screen keyboard, power and volume buttons, logs.**

## Not supported yet

- Camera, microphone, video decoding, SIM card, Bluetooth
- Installing `.hap` files from the app, several containers, the desktop's HarmonyOS
- Use without JIT: the app starts, but is far too slow
- Sound and switching off are there, but have not been checked on a phone

## Getting started

You need iOS 16 or later, a way to switch JIT on, and 9.5 GB of free storage.

1. Download the IPA from the [releases](../../releases). On the phone the app is called Droidmony. It is **not signed**: install it with SideStore, AltStore, Sideloadly or LiveContainer.
2. Open it and download the firmware (7 GB).
3. Switch JIT on, then press Start soon after. The first start takes by far the longest.

The [guide](docs/ios.md) has the details on JIT, LiveContainer, memory and the settings.

## Building

On a Mac with Xcode 26, Intel or Apple's chip:

```
git clone https://github.com/ZONGRUICHD-Rd/iDroidmony.git
cd iDroidmony
sh ios/mac.sh
```

It compiles the app and its engine and takes the parts that need Linux to be made from [test version 0.2.2](https://github.com/ZONGRUICHD-Rd/Droidmony/releases/tag/ios-v0.2.2). How every part is made: [docs/ios.md](docs/ios.md#building).

## Built on

This is a changed version of **[Droidmony](https://github.com/NarYuki/Droidmony) by [NarYuki](https://github.com/NarYuki)**, the app that runs HarmonyOS on Android without a virtual machine. Its runtime, its drivers, the name and the lower half of the icon are from there; the iPhone version (`ios/`) was added from December 2026 on. The Android app's source is still in this repository; for Android, please use the original.

| Project | What it does here | Licence |
|---|---|---|
| [Droidmony](https://github.com/NarYuki/Droidmony) | the runtime and drivers that run HarmonyOS' programs | AGPL-3.0 |
| [WindowsiOS](https://github.com/ammaarreshi/WindowsiOS), made from [Henge](https://github.com/Leviidev/Henge) | the engine that translates the machine's program | GPL-2.0 or later |
| [QEMU](https://www.qemu.org), from [UTM](https://github.com/utmapp/UTM) | the machine without JIT | GPL-2.0 |
| [Linux](https://kernel.org), [BusyBox](https://busybox.net) | the machine's system | GPL-2.0 |
| [Mesa](https://mesa3d.org), [virglrenderer](https://gitlab.freedesktop.org/virgl/virglrenderer) | OpenGL ES and Vulkan | MIT |
| [MoltenVK](https://github.com/KhronosGroup/MoltenVK) | Vulkan on Metal | Apache-2.0 |
| [OpenHarmony](https://gitee.com/openharmony) | security chip and interfaces of drivers | Apache-2.0 |

The full list is in [THIRD_PARTY.md](THIRD_PARTY.md). JIT is switched on by [StikDebug](https://github.com/StikDebug/StikDebug) or [LiveContainer-Ultimate](https://github.com/123huaiyy/LiveContainer-Ultimate), which are not part of the app. The original was inspired by [iDroid](https://github.com/tiann/iDroid). Thanks to all of them. Much of the iPhone version's code was written with Claude Code.

## License

[AGPL-3.0](LICENSE), like the original. Whoever passes on the app or a changed version has to offer its source under the same licence and keep these notices. Other people's work stays under its own licence.

## Legal

An independent project, not affiliated with or endorsed by Huawei, Apple or Google. HarmonyOS, HUAWEI and Pura are trademarks of Huawei; iPhone and iOS are trademarks of their owners; Android is a trademark of Google LLC. The icon of the Android app (`app/`) is modified from the Android robot, work created and shared by Google and used according to the [Creative Commons 3.0 Attribution License](https://creativecommons.org/licenses/by/3.0/).
