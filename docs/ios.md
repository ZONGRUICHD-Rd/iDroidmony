# Droidmony on iPhone and iPad

[简体中文](ios.zh.md)

On Android there is no virtual machine: HarmonyOS' programs run directly on the phone's own Linux kernel. iOS has no Linux kernel, lets no app start other programs and runs no code that Apple has not seen signed. So the iOS app brings the missing kernel along: **a small Linux in QEMU, and in it Droidmony's runtime with HarmonyOS**, as on Android.

```
iPhone ─ Droidmony.app (Swift) ─ QEMU ─ Linux 6.12 ─ host (ios/guest/host.cc) ─ msh ─ HarmonyOS
             screen: VNC in memory → Metal      touch, keys, battery, clock: a line of text      sound: samples → AVAudioEngine
```

## What to expect

So far HarmonyOS has only been seen running in this machine on servers, with the fast engine (JIT): on four x86 cores the first start took about 16 minutes to the setup guide and later ones 8 to 14, on four ARM cores the first start took about 10. Each page of the guide took about a minute to appear. Touch, scrolling and the network connection worked there. **On an iPhone 18 Pro (iOS 27.3, in LiveContainer-Ultimate, with JIT) HarmonyOS starts and shows the setup guide's first page, but it is far too slow to be used: a picture takes seconds.** Without JIT it had not installed a single app after about 40 minutes. **Not tested yet:** sound, the keyboard, switching off, and anything after the setup guide.

* **The processor is emulated, and it needs JIT.** Without JIT, which iOS allows only with the help of a debugger, QEMU interprets HarmonyOS' instructions (UTM calls this engine "SE"), and that is too slow to be of use. If JIT is on, the app takes the faster engine by itself.
* **Switching JIT on.** On the phone itself with [StikDebug](https://github.com/StikDebug/StikDebug#how-to-enable-jit): install it, pair the phone in its settings (from iOS 27 on without a computer) and set up its loopback VPN. Then tap "Switch JIT on with StikDebug" in Droidmony; StikDebug opens Droidmony again, which then says that JIT is on, and you tap Start soon after. From iOS 26 on a script has to prepare the engine's memory: the button sends Droidmony's own along (`ios/App/jit.js`); if you start Droidmony from StikDebug's own list, import that file and assign it there. It has to be done again after each start of the app, and Droidmony has to be signed with a development certificate (`get-task-allow`), as SideStore, AltStore and Sideloadly do.
* **In LiveContainer** open Droidmony as the only app rather than in a window: in a window it froze. If you switch "Launch with JIT" on there, choose `ios/App/jit.js` as the script; `universal.js` does not work with this engine and freezes the app. [LiveContainer-Ultimate](https://github.com/123huaiyy/LiveContainer-Ultimate) has StikDebug built in and the same button uses it. If it reports ``missing field `public_key` ``, its pairing file is of the old kind (Lockdown): pair the phone anew in its settings.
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
