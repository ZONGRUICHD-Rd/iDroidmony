# iPhone 和 iPad 上的 iOSmony

[English](ios.md)

在 Android 上其实没有虚拟机：HarmonyOS 的程序直接运行在手机自己的 Linux 内核上。iOS 没有 Linux 内核，不允许应用启动其他程序，也不运行未经签名的代码。所以 iOS 版把缺少的内核一起带上：**在虚拟机里运行一个精简的 Linux，再在里面用 Droidmony 的运行时启动 HarmonyOS**，后半部分与 Android 版相同。

```
iPhone ─ Droidmony.app (Swift) ─ 引擎 ─ Linux 6.12 ─ host (ios/guest/host.cc) ─ msh ─ HarmonyOS
             画面：内存中的图像 → Metal      触摸、按键、电量、时间：一行行文本      声音：采样 → AVAudioEngine
```

## 实际体验

从 0.2.0 起，启用 JIT 时应用使用自己的新引擎。在 iPhone 18 Pro（iOS 27.3，LiveContainer-Ultimate，启用 JIT）上，它能进入 HarmonyOS 桌面。使用 GPU（MoltenVK）并设为 60 帧时，一次运行的日志显示桌面活动时约每秒 51 帧，之后降到 26 至 34 帧，并有最长约 1 秒的停顿。使用 QEMU 的 0.1.1 在 iPhone 18 Pro（iOS 27.3，LiveContainer-Ultimate，启用 JIT）上能启动到设置向导的第一页，但慢到无法使用：出一帧画面要几秒；不启用 JIT 时，约 40 分钟后仍一个应用都没装上。**尚未测试：** 声音、键盘、关机，以及设置向导之后的大部分功能。

* **需要 JIT。** 手机和 HarmonyOS 用的是同一类处理器，所以引擎把 HarmonyOS 的大部分指令原样复制，只替换访问内存和系统的那些。iOS 只在调试器协助下允许应用生成新代码（JIT）。没有 JIT 时，应用会退回 QEMU，逐条解释执行指令（UTM 称之为 “SE”），慢到无法使用。
* **启用 JIT。** 用 [StikDebug](https://github.com/StikDebug/StikDebug#how-to-enable-jit) 可以直接在手机上完成：安装后，在它的设置里配对手机（iOS 27 起不需要电脑），并设置本地回环 VPN。然后在 iOSmony 里点“用StikDebug启用JIT”，StikDebug 会重新打开 iOSmony，显示 JIT 已启用后，尽快点“启动”。iOS 26 起，需要一个脚本为引擎准备内存：点按钮时会附带 iOSmony 自己的脚本（`ios/App/jit.js`）；如果从 StikDebug 的应用列表启动，需要在那里导入并指定这个文件。每次重新打开应用都要重做一次；iOSmony 必须用开发证书签名（带 `get-task-allow`），SideStore、AltStore、Sideloadly 都是这样。
* **在 LiveContainer 里运行**：请单独打开 iOSmony，不要用多任务窗口，否则会卡死。如果在那里打开“以 JIT 启动”，脚本请选 `ios/App/jit.js`。从 0.2.1 起，默认的 `universal.js` 应该也能用（目前只做过模拟测试）；更旧的版本不能用它。[LiveContainer-Ultimate](https://github.com/123huaiyy/LiveContainer-Ultimate) 内置了 StikDebug，点同一个按钮就会使用它。如果提示 ``missing field `public_key` ``，说明配对文件是旧格式（Lockdown），请在它的设置里重新配对手机。
* **首次启动最慢**，因为 HarmonyOS 要在这时安装自带的应用。默认跳过 200 个中的约一半（电话、信息、应用市场、语音助手、运动健康、游戏等），它们大多本来就无法在这里使用。用户可以在首页自己选择（`ios/App/Apps.swift`；哪些是系统必需的，写在 `ios/guest/apps.h` 里）。HarmonyOS 只在首次启动时读取应用清单，所以改动之后，虚拟机会告诉它一次“系统已更新”（`persist.bms.test-upgrade`）：它会安装清单里新增的应用，并移除清单里去掉的应用及其数据。
* **虚拟机内的时间走得比较慢。** HarmonyOS 会结束响应超时的服务，速度太慢时会不断重启。因此启动期间，虚拟机的时钟按处理器速度放慢到真实时间的 1/2 至 1/12；启动完成后会尽量加快，最高到真实速度。速度与 iPhone 18 Pro 相近的手机从一开始就使用真实速度，但首次启动要安装应用，仍会放慢；如果启动失败或超过两分钟，时间仍会放慢。放慢期间，只要没有程序在计算，时间就按真实速度走，因为等待不需要额外的时间（`ios/guest/pace.h`，测试见 `ios/test/pace.cc`）。动画也会相应变慢；日期、时间和声音不受影响。可在设置中修改。
* **内存。** 占用过多内存的应用会被 iOS 结束。自动设置下，12 GB 的手机给虚拟机 5 GB，8 GB 的给 3 GB，6 GB 的给 2.5 GB；每次启动时被 iOS 结束，下次就再减少一档（`Memory.ladder`）。应用首页会说明上次是怎么中断的。可用内存不足约 2.7 GB 时，虚拟机的内存会放进文件，速度更慢。IPA 中申请了 `increased-memory-limit` 权限，是否生效取决于签名方式。应用首页的“更多内存”会显示当前是否生效，以及如何用 [GetMoreRam](https://github.com/hugeBlack/GetMoreRam) 开启（在 LiveContainer 中运行时，要为 LiveContainer 开启）。
* **画面经由 Metal**，共两处。一是 HarmonyOS 自己的绘制：它的 Vulkan 调用经 Mesa 的 Venus 交给引擎，再由 MoltenVK 或 KosmicKrisp（iOS 26 及以后，尚未在 iPhone 上试过）执行。二是屏幕合成：HarmonyOS 的各个画面（壁纸、窗口、状态栏等）不再在虚拟机里合成，引擎只告诉应用每个画面在哪里，由应用用 Metal 直接从虚拟机的内存合成（`protocol/layers.h`、`ios/guest/screen.cc`、`ios/engine/gpu.c`、`ios/App/Compose.swift`、`ios/App/Screen.swift`）。如果 Metal 有问题，可在“设置 › 图形绘制”中让 HarmonyOS 改用处理器绘制（Mesa 的 lavapipe），这时会关闭页面切换动画。
* **正在用的应用优先。** HarmonyOS 会把程序分成前台应用、图形、后台等组。在 Android 上，这些分组只是没人读取的文件；在这里，它们接到了内核真正的处理器分组上（`ios/guest/groups.h`），后台程序不再和正在用的应用平分处理器。iPhone 的处理器核心有快有慢：虚拟机的前几个处理器以更高的优先级交给 iOS，并告诉虚拟机的内核它们是快核（`ios/engine/board.c`、`tree.c`）。HarmonyOS 没有分组的程序（装满应用时超过 170 个）由 iOSmony 分组：系统服务、没人在看的应用、正在启动的应用，以及只写日志的程序。
* **没事做时真正休息。** 虚拟处理器空闲时一直睡到有事为止，引擎里负责定时唤醒的线程也一样；HarmonyOS 不需要屏幕节拍时，节拍也会停下（`ios/guest/screen.cc`）。手机过热或打开“降低发热”时，较慢的虚拟处理器只使用节能核心。
* **翻译结果分段清理。** 存放翻译结果的内存满了以后，只清掉最旧的十六分之一，不再全部丢弃重来（`hv_next_part`，测试见 `ios/test/fill.c`）。
* **开机动画由 iOS 播放。** 虚拟机把固件自带的动画文件交给应用（只传一次），由手机本机解码播放（`ios/App/Film.swift`）。动画只播放一遍，最后一帧会停留到 HarmonyOS 报告启动完成（`bootevent.boot.completed`）。
* **安全芯片有自己的密钥**（`ios/guest/chip.h`、`ios/App/Chip.swift`），与 Android 上的 `Chip.kt` 相同。根密钥和令牌密钥在虚拟机内随机生成，不会离开虚拟机；认证密钥和证书由 iOS 生成，证书中注明“not a Huawei device”。首次发现没有密钥时生成，保存在数据盘中，之后不会更换。
* **液态玻璃**：由图形芯片绘制时默认与 Pura 70 相同，由处理器绘制时为最低档（设置 › HarmonyOS的玻璃效果）。
* **启动失败会自动用更稳妥的设置重试**（`ios/guest/host.cc` 中的 `Trial`）：先把液态玻璃降到最低档，再关闭处理器分组。屏幕上会列出崩溃的程序。能正常启动的设置会一直保留，直到应用更新或更改液态玻璃选项。
* **手机硬件**通过一条单独的通道交给 HarmonyOS 的驱动（`protocol/phone.h`）：`drivers/` 里的驱动像在 Android 上一样与 `ios/guest/phone.cc` 通信，再由它向应用请求：`Phone.swift`（振动、运动传感器、亮度、麦克风）、`Lens.swift`（相机）、`Decoder.swift`（视频）。图像不走这条通道，而是放在双方都能访问的内存里。已用 `ios/test/phone.cc` 和模拟的手机（`ios/engine/linux/phone.h`）测试，还没有在手机上测试。
* **安装 HAP**：`ios/App/Signer.swift` 用手机上生成的密钥签名，`ios/guest/prepare.cc` 在启动时把它加入 HarmonyOS 信任的发布者，再由 HarmonyOS 自己的 `bm` 安装。
* **驱动**：本仓库的驱动放在虚拟机的初始文件系统里（`ios/guest/files.sh`），覆盖 0.2.2 版自带的驱动。如果用它们进不了桌面，会改用旧版驱动。
* **没有的功能：** SIM 卡、电脑版固件，以及 [README](../README.zh.md#没有的功能) 中列出并说明原因的功能。
* 只支持 Pura 70 Pro+ 的固件，约占 8 GB；应用要求 9.5 GB 可用空间，其中包括 HarmonyOS 的数据。
* **图标缺失或显示不全**：v0.1.3-test6 改用图形芯片直接读取像素（[pixel.h](../ios/engine/pixel.h)），应能解决，但还没有在手机上确认。

## 安装

[Releases](../../../releases) 里的 IPA **没有签名**，需要 iOS 16 或更高版本。请用 SideStore、AltStore、Sideloadly 或自己的证书签名安装。免费 Apple ID 的签名有效期为 7 天。

1. 打开 iOSmony 下载固件（直接来自 HUAWEI 服务器，7 GB），或选择已有的完整固件包。完成前请保持应用在前台。
2. 接上充电器，点“启动”，并保持应用在前台。
3. 三指从顶部下滑可打开菜单：电源键、音量键、键盘、日志、关机。

## 构建

需要 Linux 的部分（`ios/guest`）可以手动启动 `.github/workflows/parts.yml` 重新构建，它在我们自己的 x64 机器上运行，需要 clang、lld、llvm、glslang-tools、erofs-utils、libelf-dev、qemu-user 和 podman。用 `ios/mac.sh` 在 Mac 上构建 IPA。每次改动后，`.github/workflows/ios.yml` 会在我们自己的 Mac（self-hosted runner）上自动构建；`.github/workflows/release.yml` 用来发布，需要手动启动。发布后 `.github/workflows/telegram.yml` 会自动发到 Telegram 频道，需要先设置 secret `TELEGRAM_BOT_TOKEN`（机器人要是频道管理员）和变量 `TELEGRAM_CHAT`（`@频道名`）。完整流程见 `.github/workflows-off/ios.yml`，其中需要 Linux 的步骤不在本仓库中运行：虚拟机部分在 Linux 上构建，应用在 macOS 上构建。各步骤和内部结构见[英文版](ios.md#building)。
