# Droidmony on iPhone and iPad

[简体中文](ios.zh.md)

On Android there is no virtual machine: HarmonyOS' programs run directly on the phone's own Linux kernel. iOS has no Linux kernel, lets no app start other programs and runs no code that Apple has not seen signed. So the iOS app brings the missing kernel along: **a small Linux in QEMU, and in it Droidmony's runtime with HarmonyOS**, as on Android.

```
iPhone ─ Droidmony.app (Swift) ─ QEMU ─ Linux 6.12 ─ host (ios/guest/host.cc) ─ msh ─ HarmonyOS
             screen: VNC in memory → Metal      touch, keys, battery, clock: a line of text      sound: samples → AVAudioEngine
```

## What to expect

So far HarmonyOS has only been run in this machine on a server with four x86 cores and the fast engine (JIT), **not yet on an iPhone or iPad**. On an iPhone 18 Pro the app opens and fetches the firmware; an early build then closed at Start, which is mended and checked in Apple's simulator, but not yet confirmed on a phone. On the server the first start took about 16 minutes to the setup guide and later ones 8 to 14, and each page of the guide took about a minute to appear. Touch, scrolling and the network connection worked there. Without JIT, as on iOS 26 and later, expect it to be slower for the same processor; how fast it is on a given phone is not known. **Not tested yet:** HarmonyOS without JIT, sound, the keyboard, switching off, and anything after the setup guide.

* **The processor is emulated.** Without JIT, which iOS allows only while a debugger is attached, QEMU interprets HarmonyOS' instructions (UTM calls this engine "SE"). That is many times slower than the Android version. Before iOS 26, if JIT is on, the app takes the faster engine by itself.
* **The first start is by far the longest**, since HarmonyOS installs its own apps then. By default half of the 200 (camera, phone, messages, AppGallery, assistant, health, games and others) are left out, most of which could not work here; Settings › Install all of HarmonyOS' apps brings them back for a fresh start.
* **Time runs slower inside.** HarmonyOS ends services that do not answer in time, and on a slow machine it would do so for ever. The machine's clocks therefore run at a half to a twelfth of the real time, by how fast the processor is; animations are slower to the same degree, but the date, the time of day and sound are not. It can be changed in the settings.
* **Memory.** iOS ends apps that take too much. If less than about 2.7 GB may be used, the machine's memory is put into a file, which is slower. The `increased-memory-limit` entitlement is asked for in the IPA; whether it is granted depends on how the app is signed.
* **Graphics are drawn by the processor** (Mesa's lavapipe), since the phone's GPU cannot be reached from the machine. So the animations between pages are off.
* **Not there:** camera, microphone, video decoding, SIM, the desktop firmware, several containers, HAP installation from the app.
* Only the firmware of the Pura 70 Pro+ is known to the app. It takes about 8 GB; the app asks for 9.5 GB, with room for HarmonyOS' data.
* **Known faults:** some symbols, such as those beside the setup guide's button, are drawn as dark squares.

## Installing

The IPA in the [releases](../../../releases) is **not signed**. iOS 16 or later is needed. Sign and install it with SideStore, AltStore, Sideloadly or a certificate of your own. With a free Apple ID the signature lasts seven days.

1. Open Droidmony and download the firmware (it comes from HUAWEI's server, 7 GB), or choose an update package you have. Keep the app open until it is done.
2. Put the phone on its charger, press Start, and keep the app open.
3. Three fingers, swiped down from the top, open the menu: power and volume buttons, keyboard, logs, switching off.

## Building

`.github/workflows/ios.yml` does it all: the machine's parts on Linux, the app on macOS. A version in `ios/VERSION` that has notes in `ios/notes/` and no release yet becomes one, `ios-vVERSION`.

| Step | Script |
|---|---|
| Runtime and drivers, the same as Android's | `runtime/build.sh`, `drivers/build.sh`, `chip/build.sh` |
| The first program: mounts, changes of the firmware, screen, touch, sound, clock | `ios/guest/host.sh` |
| Linux, the clock that can run slower, and TLB invalidations that do not stop all of QEMU's processors | `ios/guest/kernel.sh`, `ios/guest/kernel.config`, `ios/guest/slow.c`, `ios/guest/kernel.patch` |
| Mesa: zink for OpenGL ES, lavapipe for Vulkan, with LLVM inside | `drivers/mesa/mesa.sh gles`, `ios/guest/sysroot.sh`, `ios/guest/lavapipe.sh` |
| The images that go into the app | `ios/guest/image.sh` |
| QEMU, out of UTM's releases | `ios/tools/engine.py` |
| The app and the IPA, without an Xcode project | `ios/app.sh`, `ios/tools/check.py` |

How it is put together:

* **The firmware is not unpacked into files.** Its images (`system`, `vendor`, ...) are written as they are and mounted read-only; Droidmony's files and what changes lie over them in an overlay on the data disk. `ios/guest/prepare.cc` changes the firmware's files as `Firmware.kt` does on Android; `ios/tools/adjust.py` compares the two on a real firmware.
* **`host`** is the machine's process 1 and takes the place of Android's app: it answers HarmonyOS' drivers (`protocol/`), puts their pictures on the machine's display and passes on touch and keys. It listens on two virtio ports, `ctl` (lines of text) and `snd`.
* **The app** links nothing of QEMU: it loads the engine that fits and calls it on a thread. An iOS app cannot start it twice, so after HarmonyOS is switched off the app has to be opened again.
