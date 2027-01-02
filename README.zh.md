<p align="center"><img src="ios/App/icon.png" alt="" width="120"></p>
<h1 align="center">iOSmony</h1>
<p align="center">在 iPhone 上用一个应用运行 HarmonyOS 7。作者：<a href="https://github.com/ZONGRUICHD-Rd">ZONGRUICHD-Rd</a></p>
<p align="center"><a href="../../releases">下载</a> · <a href="#使用教程">使用教程</a> · <a href="#构建">构建</a> · <a href="#基于的项目">基于的项目</a> · <a href="README.md">English</a></p>

---

iOSmony 可以在 iPhone 上启动 HUAWEI 原版的 HarmonyOS 7（Pura 70 Pro+ 的系统）。iOS 没有 Linux 内核，也不允许应用启动其他程序，所以应用自带一个精简的 Linux 虚拟机，在里面运行 HarmonyOS。

> **早期版本。** 目前只在一台手机上进入过 HarmonyOS 桌面：iPhone 18 Pro，iOS 27.3，LiveContainer-Ultimate，启用 JIT。打开应用时仍会卡顿，其他机型还没有试过。下面标有“新”的功能只在模拟环境里逐项检查过，还没有在手机上和 HarmonyOS 一起验证。

## 功能

- **支持 JIT 的引擎。** iPhone 和 HarmonyOS 用的是同一类处理器，大部分指令可以原样执行。
- **用 Metal 绘制**：HarmonyOS 的 Vulkan 经 MoltenVK 或 KosmicKrisp 转为 Metal，屏幕也由 Metal 直接从虚拟机的内存合成。
- **自动获取固件。** 由应用从 HUAWEI 的服务器下载并处理，本仓库不包含任何固件。
- **一键启用 JIT**，通过 StikDebug 或 LiveContainer-Ultimate 内置的 StikDebug。
- **触摸、屏幕键盘、电源键和音量键、日志。**
- **使用手机硬件（新）**：相机和手电筒、麦克风、振动、运动传感器、共用亮度、旋转屏幕，以及用视频芯片解码视频（H.264、H.265）。
- **安装 `.hap`、`.hsp` 和 `.app` 文件（新）**，没有签名的会在手机上签名。
- **导入和导出文件、终端、多个 HarmonyOS 并存、信任的发布者、帧率和内存显示（新）。**
- **HarmonyOS 电脑版（新，试用）**：使用 MateBook Pro 的固件，有电脑桌面和窗口，横屏显示，屏幕上可以调出电脑键盘，也可以当触控板用。已经能在真 iPhone 上启动并进入开机向导，**能不能进桌面还没有确认**。

## 没有的功能

与 Android 上的原版 Droidmony 相比。

**iOS 不允许，所以不会做：**

| 功能 | 原因 |
|---|---|
| 不用虚拟机直接运行 | iOS 没有 Linux 内核，不允许应用启动其他程序，也不向应用开放处理器的虚拟化功能 |
| 原版的 Adreno 和 Mali 显卡驱动 | iPhone 用的是 Apple 的图形芯片，这里改走 Metal |
| SIM 卡：运营商、信号、号码、电话、短信、真实 IMEI | iOS 不向应用提供这些信息 |
| Wi-Fi 网络的名称、列表和切换 | iOS 不向应用提供网络列表；HarmonyOS 里始终显示一个已连接的网络，实际使用手机的网络 |
| 在 HarmonyOS 里使用手机的蓝牙和 NFC | 应用无法直接访问这些芯片 |
| 光线和距离传感器，在 HarmonyOS 里使用指纹和面容 | iOS 不向应用开放 |
| 在后台继续运行 | 应用不在前台时会被 iOS 暂停 |
| 针对 Android 结束子进程的设置、Shizuku | 只有 Android 才有 |

**可以做，但还没有做：**

- 关闭应用后继续下载固件：断网后会自动接着下载，但关闭应用后要重新开始
- 不启用 JIT 时可以启动，但慢到无法使用

## 使用教程

**建议使用 [LiveContainer-Ultimate](https://github.com/123huaiyy/LiveContainer-Ultimate)**（LiveContainer 增强版）：它内置 SideStore 和 StikDebug，安装应用和启用 JIT 都能在手机上完成。目前唯一成功进入桌面的手机用的就是它。

### 准备

- iPhone，至少 9.5 GB 可用空间。iOSmony 需要 iOS 16 或更高版本，LiveContainer-Ultimate 需要 iOS 17.4 或更高版本
- 已打开“设置 › 隐私与安全性 › 开发者模式”
- 充电器和稳定的 Wi-Fi（固件有 7 GB）

### 第 1 步：安装 LiveContainer-Ultimate

1. 从它的[发布页面](https://github.com/123huaiyy/LiveContainer-Ultimate/releases/latest)下载 IPA。选名称以 `Ultimate.ipa` 结尾的即可，`ThemeMod` 是带主题的版本。
2. 已有 LiveContainer 和 SideStore 时，用 SideStore 覆盖安装；第一次安装时，用电脑上的 AltServer 安装。
3. 安装时如果询问是否保留扩展，**一定要选“保留扩展（Keep App Extensions）”**，否则无法启用 JIT。
4. 按它的 [JIT 配置教程](https://github.com/123huaiyy/LiveContainer-Ultimate/blob/main/docs/JIT%E9%85%8D%E7%BD%AE%E6%95%99%E7%A8%8B.md)配对手机并设置 LocalDevVPN。iOS 27 可以直接在手机上配对，不需要电脑。
5. 在“设置 › 性能与 JIT 中心”点“测试内置 JIT / 检查并准备 DDI”，确认 JIT 可用。

### 第 2 步：安装 iOSmony

1. 从[发布页面](../../releases/latest)下载以 `-unsigned.ipa` 结尾的文件。标有 Pre-release 的是测试版，可能无法启动。
2. 在 LiveContainer 里导入这个 IPA。安装后显示的名称是 **iOSmony**（0.2.3 test 2 及更早的版本显示旧名 iDroidmony）。
3. 这样就装好了，不用选脚本，也不用打开“以 JIT 启动”：点启用 JIT 的按钮时，iOSmony 会自动带上自己的脚本。（如果一定要用“以 JIT 启动”，脚本请选 [`jit.js`](https://raw.githubusercontent.com/ZONGRUICHD-Rd/iOSmony/main/ios/App/jit.js)。）

### 第 3 步：下载 HarmonyOS

1. 打开 iOSmony，点“下载”。固件直接来自 HUAWEI 的服务器；已有完整固件包时，可以点“从文件导入…”。
2. 完成前让 iOSmony 保持在前台，切到后台会中断下载。

### 第 4 步：启动

1. 连接 LocalDevVPN。完全关闭 iOSmony，再从 LiveContainer 打开。**请单独打开，不要用多任务窗口**，否则会卡死。
2. 点“启动”。LiveContainer-Ultimate 内置的 StikDebug 会先启用 JIT，随后 HarmonyOS 自动启动。准备内存时，应用会停住一分钟左右，这是正常的。
3. 接上充电器，保持应用在前台。**首次启动耗时很长**，因为 HarmonyOS 要先启动系统服务，再安装自带的应用，之后会快一些。等待页会显示已用时间和进度；出现桌面之前请不要关闭应用。

每次重新打开应用都是这样启动。0.2.2-test1 及更早的版本要先点“用StikDebug启用JIT”，再点“启动”。

### 日常操作

| 想做什么 | 怎么做 |
|---|---|
| 打开菜单（键盘、返回、音量、电源、日志、关机） | 三指从屏幕顶部下滑 |
| 唤醒已熄灭的屏幕 | 轻点屏幕 |
| 关闭 HarmonyOS | 菜单 › 关机 |
| 再次启动 | 关闭 iOSmony，重新打开并启用 JIT |

### 应用、文件和其他功能

HarmonyOS 运行时在菜单里（三指从顶部下滑），未启动时在首页。

| 想做什么 | 怎么做 |
|---|---|
| 安装 HAP 应用 | 首页或三指菜单 › 安装HAP应用，选择 `.hap`、`.hsp` 或 `.app` 文件（不支持安卓 APK）。HarmonyOS 没启动时也能选，进入桌面后会自动安装；如果选文件没有反应：在“文件”App 里长按安装包，选“拷贝”，回来点“粘贴已拷贝的文件”；或者点“在‘文件’App中打开HAP文件夹”，直接放进去。 |
| 选择预装哪些自带应用 | 首页 › 选择预装应用：可选“推荐”“精简”“全部”，也可以逐个勾选。首次启动前选好，就只装选中的；以后再改，下次启动时会自动补装或移除。**移除应用会同时删除它的数据。** 不推荐“全部”：后台程序会多很多，整个系统变慢，手机更烫 |
| 导入或导出文件 | 菜单 › 文件；文件位于 HarmonyOS 文件管理的“下载”中 |
| 以 root 身份运行命令 | 菜单 › 终端 |
| 再建一个有独立应用和数据的 HarmonyOS | 首页 › 多个HarmonyOS |
| 使用 HarmonyOS 电脑版 | 还没下载过固件时，在首页选“电脑版”；已经在用手机版时，点首页 › 多个HarmonyOS › 新建电脑版。电脑版的固件要单独下载（12 GB），需要 17.5 GB 可用空间，完成后占用约 13 GB |
| 调出电脑键盘 | 菜单 › 键盘；拖动上方的横条可以移动，点箭头收起 |
| 移动鼠标指针、点右键 | 菜单 › 触控板：单指移动，轻点是左键，双指轻点是右键，双指滑动是滚动，轻点后再按住可以拖动。iPad 也可以直接接鼠标 |
| 放大或缩小电脑桌面上的内容 | 设置 › 桌面大小 |
| 接受其他发布者的应用 | 首页 › 信任的发布者；请只添加你信任的证书 |
| 关闭相机、旋转或共用亮度 | 设置 › 手机硬件（视频芯片解码在“设置 › 高级”） |

HarmonyOS 第一次使用相机和麦克风时，iOS 会询问是否允许。HarmonyOS 自带的相机和视频播放器只在首次启动时安装：从旧版本更新后想要它们，需要新建一个 HarmonyOS，或清除数据。

### 建议的设置

| 设置 | 建议 |
|---|---|
| 图形绘制（在“高级”里） | “Metal：MoltenVK”（默认），已在 iPhone 18 Pro 上用过；无法启动或画面异常时改用“处理器” |
| 动画效果 | 打开；手机较慢时可以关闭 |
| HarmonyOS的玻璃效果 | “与Pura 70相同”（默认）；“完整”效果更多，“最少”更快 |
| 每秒帧数 | 60（默认）；120 Hz 屏幕的手机可以选 120，但会明显更热、更耗电 |
| 降低发热 | 手机烫手时打开：最多每秒 60 帧，虚拟机更多使用节能核心，速度略慢 |
| 预装应用 | 不在设置里，在首页的“选择预装应用”（见上文） |
| 画面宽度 | 720（默认）；480 更快，1080 更清晰 |
| 内存、处理器核心、HarmonyOS内的时间（在“高级”里） | 保持“自动” |

请在启动 HarmonyOS 之前修改。

### 常见问题

| 现象 | 解决办法 |
|---|---|
| 提示调试器没有回应 | 如果打开了“以 JIT 启动”，请关掉它，或重新选择 `jit.js`；然后完全关闭 iOSmony 后再打开 |
| ``missing field `public_key` `` | 配对文件是旧格式，请在 LiveContainer-Ultimate 里重新配对手机 |
| 无法连接 `10.7.0.1` | 打开 LocalDevVPN，并关闭其他 VPN |
| 提示缺少 `LiveProcess.appex` | 重新安装 LiveContainer-Ultimate，并选择保留扩展 |
| 停在“0个应用”或等待页不动 | 先确认 JIT 已启用；没有 JIT 时要几个小时。然后关闭应用，重新启动：没完成的首次启动会自动清理并重来。预装的应用选得越多就越慢，可以先少选一些，以后随时能加 |
| 一直很慢 | 确认 JIT 已启用，并且没有打开“不使用JIT” |
| 上次运行意外结束 | 首页会写明原因。如果是内存：把“内存”保持为“自动”，再启动一次，虚拟机会自动少用一些；也可以关闭其他应用，或按“更多内存”里的步骤提高上限。如果是应用崩溃，请把那条提示截图发给我们 |
| 更新后 HarmonyOS 进不了桌面 | 应用会自动改用旧版驱动重试；仍不行时，打开“设置 › 高级 › 使用旧版驱动” |
| 手机很烫 | 打开“设置 › 降低发热”，宽度选 720，预装应用少选一些 |
| 打开应用时卡顿 | 已知问题，正在改进 |

更新时直接覆盖安装。**不要先删除 iOSmony**，否则固件和 HarmonyOS 里的数据会一起删除。

不使用 LiveContainer 时，也可以用 SideStore、AltStore 或 Sideloadly 签名安装，并用 [StikDebug](https://github.com/StikDebug/StikDebug#how-to-enable-jit) 启用 JIT。原理和更多细节见[技术说明](docs/ios.zh.md)。

## 构建

在装有 Xcode 26 的 Mac 上运行，Intel 和 Apple 芯片都可以：

```
git clone https://github.com/ZONGRUICHD-Rd/iOSmony.git
cd iOSmony
sh ios/mac.sh
```

它会编译应用和引擎；需要在 Linux 上制作的部分取自[测试版 0.2.2](https://github.com/ZONGRUICHD-Rd/Droidmony/releases/tag/ios-v0.2.2)。各部分的制作方法见[技术说明](docs/ios.md#building)。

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
