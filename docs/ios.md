# Droidmony on iPhone and iPad

[简体中文](ios.zh.md)

On Android there is no virtual machine: HarmonyOS' programs run directly on the phone's own Linux kernel. iOS has no Linux kernel, lets no app start other programs and runs no code that Apple has not seen signed. So the iOS app brings the missing kernel along: **a small Linux in a virtual machine, and in it Droidmony's runtime with HarmonyOS**, as on Android.

```
iPhone ─ Droidmony.app (Swift) ─ engine ─ Linux 6.12 ─ host (ios/guest/host.cc) ─ msh ─ HarmonyOS
             screen: pictures in memory → Metal     touch, keys, battery, clock: a line of text      sound: samples → AVAudioEngine
```

## What to expect

Since version 0.2.0 the app has an engine of its own for phones with JIT. On an iPhone 18 Pro (iOS 27.3, in LiveContainer-Ultimate, with JIT) it brings HarmonyOS to its desktop. With the GPU (MoltenVK) and 60 pictures per second set, a log of one run showed about 51 per second while the desktop moved, but 26 to 34 later on, with halts of up to a second. Version 0.1.1, with QEMU, did start on an iPhone 18 Pro (iOS 27.3, in LiveContainer-Ultimate, with JIT) up to the setup guide's first page, but was far too slow to be used: a picture took seconds. Without JIT it had not installed a single app after about 40 minutes. **Not tested yet:** sound, the keyboard, switching off, and most of what comes after the setup guide.

* **It needs JIT.** Phone and HarmonyOS have the same kind of processor, so the engine copies most of HarmonyOS' instructions as they are and only replaces those that reach memory or the system. iOS allows new code only with the help of a debugger (JIT). Without it the app falls back to QEMU, which interprets every instruction (UTM calls this engine "SE"), and that is too slow to be of use.
* **Switching JIT on.** On the phone itself with [StikDebug](https://github.com/StikDebug/StikDebug#how-to-enable-jit): install it, pair the phone in its settings (from iOS 27 on without a computer) and set up its loopback VPN. Then tap "Switch JIT on with StikDebug" in Droidmony; StikDebug opens Droidmony again, which then says that JIT is on, and you tap Start soon after. From iOS 26 on a script has to prepare the engine's memory: the button sends Droidmony's own along (`ios/App/jit.js`); if you start Droidmony from StikDebug's own list, import that file and assign it there. It has to be done again after each start of the app, and Droidmony has to be signed with a development certificate (`get-task-allow`), as SideStore, AltStore and Sideloadly do.
* **In LiveContainer** open Droidmony as the only app rather than in a window: in a window it froze. If you switch "Launch with JIT" on there, choose `ios/App/jit.js` as the script. From 0.2.1 on `universal.js`, its default, should do as well (so far only tried in a simulation); it does not work with older versions. [LiveContainer-Ultimate](https://github.com/123huaiyy/LiveContainer-Ultimate) has StikDebug built in and the same button uses it. If it reports ``missing field `public_key` ``, its pairing file is of the old kind (Lockdown): pair the phone anew in its settings.
* **The first start is by far the longest**, since HarmonyOS installs its own apps then. By default about half of the 200 (phone, messages, AppGallery, assistant, health, games and others) are left out, most of which could not work here. The user chooses among them on the first page (`ios/App/Apps.swift`; `ios/guest/apps.h` knows which ones HarmonyOS needs). HarmonyOS reads its list of apps only at the first start, so after a change the machine tells it once that the system was updated (`persist.bms.test-upgrade`): it then installs what is new in the list and removes what is gone from it, with its data.
* **Time runs slower inside.** HarmonyOS ends services that do not answer in time, and on a slow machine it would do so for ever. While it starts, the machine's clocks therefore run at a half to a twelfth of the real time, by how fast the processor is; once it is up they go as fast as the processors allow, up to the real time. A phone about as fast as an iPhone 18 Pro uses the real time from the beginning, except for the first start, which installs the apps; if such a start fails or takes more than two minutes, time is slowed down after all. While nothing is being calculated, time runs as on the wall during a slow start too, for waiting needs no extra time (`ios/guest/pace.h`, tested by `ios/test/pace.cc`). Animations are slower to the same degree, but the date, the time of day and sound are not. It can be changed in the settings.
* **Memory.** iOS ends apps that take too much. By itself the machine gets 5 GB on a phone with 12 GB, 3 GB with 8 GB and 2.5 GB with 6 GB, and one step less after each start that iOS has ended (`Memory.ladder`). The app's first screen then says how the last run ended. If less than about 2.7 GB may be used, the machine's memory is put into a file, which is slower. The `increased-memory-limit` entitlement is asked for in the IPA; whether it is granted depends on how the app is signed. "More memory" on the app's first screen shows what is in force, and how [GetMoreRam](https://github.com/hugeBlack/GetMoreRam) switches it on (inside LiveContainer it has to be on for LiveContainer).
* **Graphics go through Metal**, twice. HarmonyOS' own drawing: its Vulkan calls go through Mesa's Venus to the engine, which makes them with MoltenVK, or KosmicKrisp (iOS 26 or later, not tried on an iPhone). And the screen: HarmonyOS' pictures (wallpaper, windows, status bar...) are not put together inside the machine; the engine passes on where each one lies, and the app has Metal put them together straight from the machine's memory (`protocol/layers.h`, `ios/guest/screen.cc`, `ios/engine/gpu.c`, `ios/App/Compose.swift`, `ios/App/Screen.swift`). Settings › Drawing gives HarmonyOS' own drawing back to the processors (Mesa's lavapipe), where Metal makes trouble; the animations between pages are off then.
* **What is in front goes first.** HarmonyOS sorts its programs into groups: the app in front, the graphics, the background and so on. On Android those are files nobody reads; here they are the kernel's own processor groups (`ios/guest/groups.h`), so background programs no longer take turns with the app that is being used. iPhones have fast and slow processor cores; the first of the machine's processors are given to iOS as more urgent, and the machine's kernel is told that they are the fast ones (`ios/engine/board.c`, `tree.c`). Those that HarmonyOS puts into no group, more than 170 with all of its apps, are sorted by Droidmony: services, apps nobody looks at, apps being started, and programs that only write logs.
* **Nothing to do means rest.** A virtual processor without work sleeps until there is some, and so does the engine's thread that makes them look up; the beats of the screen stop while HarmonyOS does not listen to them (`ios/guest/screen.cc`). When the phone is hot, or "Keep the phone cool" is on, the slower virtual processors stay on the efficient cores.
* **Translated code goes piece by piece.** When the memory for it is full, the oldest sixteenth is dropped instead of everything (`hv_next_part`; the test is `ios/test/fill.c`).
* **The boot film is played by iOS.** The machine hands the firmware's own film to the app, once, and the app plays it with the phone's means (`ios/App/Film.swift`). It is played once, and its last picture stays until HarmonyOS says that it has started (`bootevent.boot.completed`).
* **The security chip has its keys** (`ios/guest/chip.h`, `ios/App/Chip.swift`), as `Chip.kt` makes them on Android. The root key and the token key are drawn in the machine and never leave it; the attestation keys and certificates, which say "not a Huawei device", are made by iOS. They are made at the first start that has none, lie on the data disk, and are never replaced.
* **Liquid glass** has the Pura 70's own level where the graphics chip draws, and the least where the processors do (Settings › HarmonyOS' glass).
* **A start that fails is tried again more carefully** (`Trial` in `ios/guest/host.cc`): first with the least glass, then also without the processor groups. The screen names the programs that have crashed. What has worked is kept until the app is updated or another glass is chosen.
* **The phone's parts** go to HarmonyOS' drivers over a line of their own (`protocol/phone.h`): the drivers in `drivers/` speak to `ios/guest/phone.cc` as they do to Android's app, and that asks `ios/App/Phone.swift` (vibration, motion, light, microphone), `Lens.swift` (cameras) and `Decoder.swift` (films). Pictures do not go through the line; they lie in memory both sides see. Tested by `ios/test/phone.cc`, with a made-up phone (`ios/engine/linux/phone.h`), not on a phone.
* **HAP installation:** `ios/App/Signer.swift` signs with a key made on the phone, which `ios/guest/prepare.cc` adds to the publishers HarmonyOS trusts at its start. HarmonyOS' own `bm` installs.
* **Drivers:** those of this repository lie in the machine's first file system (`ios/guest/files.sh`) over those of release 0.2.2. If HarmonyOS does not reach its desktop with them, the older ones are used.
* **Not there:** SIM, the desktop firmware, and what the [README](../README.md#what-is-missing) lists with its reasons.
* Only the firmware of the Pura 70 Pro+ is known to the app. It takes about 8 GB; the app asks for 9.5 GB, with room for HarmonyOS' data.
* **Icons that are missing or incomplete:** from v0.1.3-test6 on the graphics chip reads the pixels itself ([pixel.h](../ios/engine/pixel.h)). That should cure it; not confirmed on a phone yet.

## Installing

The IPA in the [releases](../../../releases) is **not signed**. iOS 16 or later is needed. Sign and install it with SideStore, AltStore, Sideloadly or a certificate of your own. With a free Apple ID the signature lasts seven days.

1. Open Droidmony and download the firmware (it comes from HUAWEI's server, 7 GB), or choose an update package you have. Keep the app open until it is done.
2. Put the phone on its charger, press Start, and keep the app open.
3. Three fingers, swiped down from the top, open the menu: power and volume buttons, keyboard, logs, switching off.

## Building

The parts that need Linux (`ios/guest`) can be made again with `.github/workflows/parts.yml`, started by hand, on an x64 machine of our own with clang, lld, llvm, glslang-tools, erofs-utils, libelf-dev, qemu-user and podman. `ios/mac.sh` makes the IPA on a Mac; `.github/workflows/ios.yml` does so at every change, on a Mac of our own (a self-hosted runner), and `.github/workflows/release.yml` makes a release of it, started by hand. `.github/workflows-off/ios.yml` shows all the steps, also those that need Linux and do not run in this repository: the machine's parts on Linux, the app on macOS.

| Step | Script |
|---|---|
| Runtime and drivers, the same as Android's | `runtime/build.sh`, `drivers/build.sh`, `chip/build.sh` |
| The first program: mounts, changes of the firmware, screen, touch, sound, clock; then `ios/guest/made.sh` puts it where `ios/mac.sh` takes it from | `ios/guest/host.sh` |
| Linux, the clock that can run slower, and TLB invalidations that suit the engines | `ios/guest/kernel.sh`, `ios/guest/kernel.config`, `ios/guest/slow.c`, `ios/guest/kernel.patch` |
| Mesa: zink for OpenGL ES, lavapipe for Vulkan, with LLVM inside | `drivers/mesa/mesa.sh gles`, `ios/guest/sysroot.sh`, `ios/guest/lavapipe.sh` |
| The images that go into the app | `ios/guest/image.sh` |
| Mesa's Venus, for drawing with the phone's GPU | `ios/guest/venus.sh` |
| The engine: WindowsiOS with Droidmony's board and devices, and virglrenderer's Venus part | `ios/engine/engine.sh` |
| QEMU and the Vulkan drivers, out of UTM's releases | `ios/tools/engine.py` |
| The app and the IPA, without an Xcode project | `ios/app.sh`, `ios/tools/check.py` |

How it is put together:

* **The firmware is not unpacked into files.** Its images (`system`, `vendor`, ...) are written as they are and mounted read-only; Droidmony's files and what changes lie over them in an overlay on the data disk. `ios/guest/prepare.cc` changes the firmware's files as `Firmware.kt` does on Android; `ios/tools/adjust.py` compares the two on a real firmware.
* **`host`** is the machine's process 1 and takes the place of Android's app: it answers HarmonyOS' drivers (`protocol/`), puts their pictures on the machine's display and passes on touch and keys. It listens on two virtio ports, `ctl` (lines of text) and `snd`.
* **The app** links no engine: it loads the engine that fits and calls it on a thread. An iOS app cannot start it twice, so after HarmonyOS is switched off the app has to be opened again.
