<p align="center"><img src="ios/App/icon.png" alt="" width="120"></p>
<h1 align="center">iDroidmony</h1>
<p align="center">在 iPhone 上用一个应用运行 HarmonyOS 7。作者：<a href="https://github.com/ZONGRUICHD-Rd">ZONGRUICHD-Rd</a></p>
<p align="center"><a href="../../releases">下载</a> · <a href="docs/ios.zh.md">使用说明</a> · <a href="#构建">构建</a> · <a href="#基于的项目">基于的项目</a> · <a href="README.md">English</a></p>

---

iDroidmony 可以在 iPhone 上启动 HUAWEI 原版的 HarmonyOS 7（Pura 70 Pro+ 的系统）。iOS 没有 Linux 内核，也不允许应用启动其他程序，所以应用自带一个精简的 Linux 虚拟机，在里面运行 HarmonyOS。

> **早期版本。** 目前只在一台手机上进入过 HarmonyOS 桌面：iPhone 18 Pro，iOS 27.3，LiveContainer-Ultimate，启用 JIT。打开应用时仍会卡顿，其他机型还没有试过。

## 功能

- **支持 JIT 的引擎。** iPhone 和 HarmonyOS 用的是同一类处理器，大部分指令可以原样执行。
- **用手机的 GPU 绘制**（试验）：HarmonyOS 的 Vulkan 经 MoltenVK 或 KosmicKrisp 转为 Metal。
- **自动获取固件。** 由应用从 HUAWEI 的服务器下载并处理，本仓库不包含任何固件。
- **一键启用 JIT**，通过 StikDebug 或 LiveContainer-Ultimate 内置的 StikDebug。
- **触摸、屏幕键盘、电源键和音量键、日志。**

## 尚未支持

- 相机、麦克风、视频解码、SIM 卡、蓝牙
- 在应用里安装 `.hap`、多个容器、桌面版 HarmonyOS
- 不启用 JIT 时可以启动，但慢到无法使用
- 声音和关机功能已经写好，但还没有在手机上验证

## 开始使用

需要 iOS 16 或更高版本、能启用 JIT 的方法，以及 9.5 GB 可用空间。

1. 从[发布页面](../../releases)下载 IPA，安装后在手机上显示的名称是 Droidmony。它**没有签名**，请用 SideStore、AltStore、Sideloadly 或 LiveContainer 安装。
2. 打开应用，下载固件（7 GB）。
3. 启用 JIT，然后尽快点“启动”。首次启动最慢。

JIT、LiveContainer、内存和各项设置见[使用说明](docs/ios.zh.md)。

## 构建

在装有 Xcode 26 的 Mac 上运行，Intel 和 Apple 芯片都可以：

```
git clone https://github.com/ZONGRUICHD-Rd/iDroidmony.git
cd iDroidmony
sh ios/mac.sh
```

它会编译应用和引擎；需要在 Linux 上制作的部分取自[测试版 0.2.2](https://github.com/ZONGRUICHD-Rd/Droidmony/releases/tag/ios-v0.2.2)。各部分的制作方法见[使用说明](docs/ios.zh.md)。

## 基于的项目

本项目是 **[NarYuki](https://github.com/NarYuki) 的 [Droidmony](https://github.com/NarYuki/Droidmony)** 的修改版。原项目不用虚拟机就能在 Android 上运行 HarmonyOS，本项目的运行时、驱动、名称和图标的下半部分都来自它；iPhone 版（`ios/`）自 2026 年 12 月起加入。仓库里仍保留 Android 版的源代码，Android 用户请使用原项目。

| 项目 | 在这里的作用 | 许可证 |
|---|---|---|
| [Droidmony](https://github.com/NarYuki/Droidmony) | 运行 HarmonyOS 程序的运行时和驱动 | AGPL-3.0 |
| [WindowsiOS](https://github.com/ammaarreshi/WindowsiOS)，源自 [Henge](https://github.com/Leviidev/Henge) | 翻译虚拟机程序的引擎 | GPL-2.0 或更高版本 |
| [QEMU](https://www.qemu.org)，取自 [UTM](https://github.com/utmapp/UTM) | 不启用 JIT 时的虚拟机 | GPL-2.0 |
| [Linux](https://kernel.org)、[BusyBox](https://busybox.net) | 虚拟机里的系统 | GPL-2.0 |
| [Mesa](https://mesa3d.org)、[virglrenderer](https://gitlab.freedesktop.org/virgl/virglrenderer) | OpenGL ES 和 Vulkan | MIT |
| [MoltenVK](https://github.com/KhronosGroup/MoltenVK) | 在 Metal 上实现 Vulkan | Apache-2.0 |
| [OpenHarmony](https://gitee.com/openharmony) | 安全芯片和驱动接口 | Apache-2.0 |

完整列表见 [THIRD_PARTY.md](THIRD_PARTY.md)。JIT 由 [StikDebug](https://github.com/StikDebug/StikDebug) 或 [LiveContainer-Ultimate](https://github.com/123huaiyy/LiveContainer-Ultimate) 启用，它们不包含在应用里。原项目的灵感来自 [iDroid](https://github.com/tiann/iDroid)。感谢以上所有项目。iPhone 版的大量代码是借助 Claude Code 编写的。

## 许可证

与原项目相同，采用 [AGPL-3.0](LICENSE)。分发本应用或修改版时，必须以相同许可证提供源代码，并保留这些声明。他人的成果适用各自的许可证。

## 权利声明

本项目是独立项目，与 Huawei、Apple 和 Google 没有关联，也未获其认可。HarmonyOS、HUAWEI 和 Pura 是 Huawei 的商标，iPhone 和 iOS 是其各自所有者的商标，Android 是 Google LLC 的商标。Android 版（`app/`）的图标由 Google 创建并共享的 Android 机器人修改而成，依照[知识共享 署名 3.0](https://creativecommons.org/licenses/by/3.0/) 许可证使用。
