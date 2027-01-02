<p align="center"><img src="ios/App/icon.png" alt="" width="120"></p>
<h1 align="center">iOSmony</h1>
<p align="center">HarmonyOS 7 on an iPhone, in an app. By <a href="https://github.com/ZONGRUICHD-Rd">ZONGRUICHD-Rd</a>.</p>
<p align="center"><a href="../../releases">Download</a> · <a href="#how-to-use-it">How to use it</a> · <a href="#building">Build</a> · <a href="#built-on">Built on</a> · <a href="README.zh.md">简体中文</a></p>

---

iOSmony starts HUAWEI's own HarmonyOS 7, the one of the Pura 70 Pro+, on an iPhone. iOS has no Linux kernel and lets no app start other programs, so the app brings a small Linux in a virtual machine along and runs HarmonyOS in it.

> **An early version.** It has reached HarmonyOS' desktop on one phone: an iPhone 18 Pro with iOS 27.3, in LiveContainer-Ultimate, with JIT. Opening apps still stutters. No other model has been tried. What is marked "new" below has been checked piece by piece in an emulator and a simulator, not yet with HarmonyOS on a phone.

## What it does

- **An engine for JIT.** iPhone and HarmonyOS have the same kind of processor, so most instructions are taken over as they are.
- **Drawing with Metal:** HarmonyOS' Vulkan goes to Metal through MoltenVK or KosmicKrisp, and Metal puts the screen together straight from the machine's memory.
- **The firmware from HUAWEI's server**, fetched and prepared by the app itself. None of it is in this repository.
- **JIT with one button**, by StikDebug or the one inside LiveContainer-Ultimate.
- **Touch, on-screen keyboard, power and volume buttons, logs.**
- **The phone's own parts (new):** cameras and flashlight, microphone, vibration, motion sensors, shared brightness, turning the screen, and films (H.264, H.265) decoded by the video chip.
- **Installing `.hap`, `.hsp` and `.app` files (new)**, signed on the phone where nobody has signed them.
- **Files in and out, a shell, several HarmonyOS side by side, publishers you trust, a gauge for speed and memory (new).**
- **HarmonyOS for computers (new, for trying out):** the MateBook Pro's firmware, with its desktop and windows, on the iPhone's side, with a computer's keyboard on the screen and the screen as a touchpad. It has started on a real iPhone as far as its first setup; that it gets to the desktop is **not confirmed yet**.

## What is missing

Compared with the original Droidmony for Android.

**iOS does not allow it, so it will not come:**

| What | Why |
|---|---|
| Running without a virtual machine | iOS has no Linux kernel, lets no app start programs, and gives apps no access to the processor's means for virtual machines |
| The original's drivers for Adreno and Mali graphics chips | an iPhone has Apple's; the way through Metal takes their place |
| SIM card: operator, signal, number, calls, messages, the real IMEI | iOS tells apps none of this |
| Wi-Fi networks: name, list, choosing one | iOS gives apps no list; HarmonyOS sees one connection that is always there and uses the phone's |
| Bluetooth and NFC of the phone inside HarmonyOS | apps get no access to the chips themselves |
| Light and proximity sensors, fingerprint and face for HarmonyOS | iOS keeps them to itself |
| Running on in the background | iOS halts apps that are not in front |
| Android's settings against ended child processes, Shizuku | exist on Android only |

**Possible, but not done:**

- Going on with the firmware's download after the app was closed: a lost connection is taken up again, a closed app begins anew
- Use without JIT: the app starts, but is far too slow

## How to use it

**[LiveContainer-Ultimate](https://github.com/123huaiyy/LiveContainer-Ultimate) is recommended**, an extended LiveContainer: SideStore and StikDebug are built in, so apps are installed and JIT is switched on on the phone itself. The one phone that has reached the desktop so far uses it. Its interface and guides are mostly in Chinese; names in quotation marks below are translated.

### What you need

- An iPhone with 9.5 GB of free storage. iOSmony needs iOS 16 or later, LiveContainer-Ultimate iOS 17.4 or later
- Developer Mode, switched on in Settings › Privacy & Security
- A charger and good Wi-Fi (the firmware has 7 GB)

### Step 1: install LiveContainer-Ultimate

1. Download the IPA from its [releases](https://github.com/123huaiyy/LiveContainer-Ultimate/releases/latest): the one that ends in `Ultimate.ipa`; `ThemeMod` is the one with themes.
2. If you have LiveContainer and SideStore already, install it over them with SideStore. Otherwise use AltServer on a computer.
3. If you are asked about extensions, **choose "Keep App Extensions"**: JIT does not work without them.
4. Pair the phone and set up LocalDevVPN as its [JIT guide](https://github.com/123huaiyy/LiveContainer-Ultimate/blob/main/docs/JIT%E9%85%8D%E7%BD%AE%E6%95%99%E7%A8%8B.md) (Chinese) says. With iOS 27 no computer is needed for pairing.
5. In its settings, open the performance and JIT centre (性能与 JIT 中心) and run the test of the built-in JIT.

### Step 2: install iOSmony

1. Download the file ending in `-unsigned.ipa` from the [releases](../../releases/latest). Those marked Pre-release are tests and may not start.
2. Import the IPA in LiveContainer. The app is called **iOSmony** there (0.2.3 test 2 and older: iDroidmony, its former name).
3. That is all: no script and no "Launch with JIT" are needed. iOSmony hands its own script over when you tap the button for JIT. (If you do use "Launch with JIT", choose [`jit.js`](https://raw.githubusercontent.com/ZONGRUICHD-Rd/iOSmony/main/ios/App/jit.js) as its script.)

### Step 3: download HarmonyOS

1. Open iOSmony and tap Download. The firmware comes from HUAWEI's server; if you have a full package already, use "From a file…".
2. Keep iOSmony open until it is done: iOS stops the download in the background.

### Step 4: start

1. Connect LocalDevVPN. Close iOSmony completely and open it from LiveContainer again, **as the only app and not in a window**: in a window it freezes.
2. Tap Start. The StikDebug inside LiveContainer-Ultimate switches JIT on, then HarmonyOS starts by itself. The app stands still for about a minute while the memory is prepared; that is normal.
3. Leave the phone on its charger and the app open. **The first start takes very long**, since HarmonyOS starts its services and then installs its own apps; later ones are quicker. The waiting page shows the time and how far it is. Do not close the app before the desktop is there.

This is repeated each time the app is opened. Up to 0.2.2-test1 JIT has a button of its own, "Switch JIT on with StikDebug", and Start has to be tapped afterwards.

### Everyday use

| To | Do this |
|---|---|
| open the menu (keyboard, back, volume, power, logs, switching off) | swipe down from the top with three fingers |
| wake the screen | tap it |
| switch HarmonyOS off | menu › Switch off |
| start it again | close iOSmony, open it and switch JIT on again |

### Apps, files and more

These are in the menu while HarmonyOS runs (three fingers down from the top), or on the first screen before it does.

| To | Do this |
|---|---|
| install HAP apps | first page or menu › Install apps (HAP), then choose `.hap`, `.hsp` or `.app` files (not Android's APK). This also works before HarmonyOS runs: they are installed once the desktop is there. If choosing a file does nothing: hold the package in the Files app, tap Copy, and tap "Paste a copied file" here; or tap "Open the HAP folder in Files" and put it there |
| choose which of HarmonyOS' own apps are installed | first page › Preinstalled apps: "Usual", "Least", "All", or one by one. Before the first start only the chosen ones are installed; changed later, the next start adds and removes. **Removing an app deletes its data.** "All" is not recommended: many more programs run in the background, everything gets slower and the phone hotter |
| bring files in or take them out | menu › Files; they lie under Downloads in HarmonyOS' file manager |
| run commands as root | menu › Shell |
| have a second HarmonyOS with its own apps and data | first screen › Several HarmonyOS |
| use HarmonyOS for computers | before the first download: choose “Computer” on the first screen. Later: first screen › Several HarmonyOS › Another one for computers. Its firmware is a download of its own (12 GB), needs 17.5 GB of free space and takes about 13 GB afterwards |
| bring up the computer's keyboard | menu › Keyboard; its bar moves it, the arrow puts it away |
| move the pointer, click with the right button | menu › Touchpad: one finger moves, a tap clicks, two fingers tap for the right button and scroll, a tap and then holding drags. On an iPad a mouse works as well |
| make everything on the computer's desktop larger or smaller | settings › Size of the desktop |
| accept the apps of another publisher | first screen › Trusted publishers; only add certificates you trust |
| switch camera, turning or shared brightness off | Settings › The phone's parts (the video chip: Settings › Advanced) |

iOS asks for the camera and the microphone when HarmonyOS first uses them. HarmonyOS' own Camera app and video player are only installed at a first start: if you come from an older version and want them, make another HarmonyOS, or erase the data.

### Suggested settings

| Setting | Suggestion |
|---|---|
| Drawing | "Metal: MoltenVK" (the default), used on an iPhone 18 Pro; choose "Processors" if HarmonyOS does not start or the picture is wrong |
| Animations | on; off makes slow phones quicker |
| HarmonyOS' glass | "As on the Pura 70" (the default); "Full" has more of it, "Least" is quicker |
| Pictures per second | 60 (the default); 120 can be chosen on a phone whose screen has 120 Hz, which makes it much warmer |
| Keep the phone cool | for a phone that gets hot: 60 pictures in a second at most and more work for the efficient cores, a little slower |
| Preinstalled apps | on the first page, not in the settings: choose which of HarmonyOS' own apps are installed (see above) |
| Width | 720 (the default); 480 is quicker, 1080 sharper |
| Memory, Processor cores, Time in HarmonyOS | Automatic |

Change them before HarmonyOS is started.

### Troubleshooting

| What you see | What to do |
|---|---|
| The debugger has not answered | if "Launch with JIT" is on, switch it off or choose `jit.js` anew; close iOSmony completely and open it again |
| ``missing field `public_key` `` | the pairing file is of the old kind: pair the phone anew in LiveContainer-Ultimate |
| `10.7.0.1` cannot be reached | switch LocalDevVPN on and other VPNs off |
| `LiveProcess.appex` is missing | install LiveContainer-Ultimate again and keep the extensions |
| It stays at "0 apps", or the waiting page does not move | make sure that JIT is on: without it the start takes hours. Then close the app and start again: a first start that was not finished is cleaned up and begun anew by itself. The more preinstalled apps are chosen, the longer it takes; more can be added later |
| It is very slow all the time | check that JIT is on and "Never use JIT" is off |
| The last run ended unexpectedly | the first screen says why. If it was the memory: leave "Memory" on Automatic and start again, the machine then gets less by itself; close other apps, or raise the limit as "More memory" describes. If a part of the app crashed, please send us a picture of that message |
| HarmonyOS no longer reaches its desktop after an update | it is tried again with the older drivers by itself; otherwise switch Settings › Advanced › Older drivers on |
| The phone gets hot | switch on Settings › Keep the phone cool, choose a width of 720, and choose fewer preinstalled apps |
| Opening apps stutters | known, and being worked on |

Install new versions over the old one. **Do not delete iOSmony first**: the firmware and HarmonyOS' data would go with it.

Without LiveContainer, the IPA can be signed and installed with SideStore, AltStore or Sideloadly, and [StikDebug](https://github.com/StikDebug/StikDebug#how-to-enable-jit) switches JIT on. How it all works: [technical notes](docs/ios.md).

## Building

On a Mac with Xcode 26, Intel or Apple's chip:

```
git clone https://github.com/ZONGRUICHD-Rd/iOSmony.git
cd iOSmony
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
