# iPhone 和 iPad 上的 Droidmony

[English](ios.md)

在 Android 上其实没有虚拟机：HarmonyOS 的程序直接运行在手机自己的 Linux 内核上。iOS 没有 Linux 内核，不允许应用启动其他程序，也不运行未经签名的代码。所以 iOS 版把缺少的内核一起带上：**用 QEMU 运行一个精简的 Linux，再在里面用 Droidmony 的运行时启动 HarmonyOS**，后半部分与 Android 版相同。

```
iPhone ─ Droidmony.app (Swift) ─ QEMU ─ Linux 6.12 ─ host (ios/guest/host.cc) ─ msh ─ HarmonyOS
             画面：内存中的 VNC → Metal      触摸、按键、电量、时间：一行行文本      声音：采样 → AVAudioEngine
```

## 实际体验

目前只在服务器上用快速引擎（JIT）运行过这个虚拟机：4 核 x86 上首次启动约 16 分钟进入设置向导，之后每次 8 至 14 分钟；4 核 ARM 上首次启动约 10 分钟。向导每翻一页约 1 分钟；触摸、滚动和网络连接正常。**还没有在 iPhone 或 iPad 上跑起来过。** 在 iPhone 18 Pro（iOS 27.3）上不启用 JIT 时，虚拟机和其中的 Linux 可以启动，但约 40 分钟后 HarmonyOS 仍一个应用都没装上。iOS 26 及以后启用 JIT 的方法（见下）是**新加的，还没有在手机上试过**。**尚未测试：** 声音、键盘、关机，以及设置向导之后的一切。

* **处理器是模拟的，而且需要 JIT。** iOS 只在调试器协助下允许 JIT。没有 JIT 时，QEMU 用解释方式执行 HarmonyOS 的指令（UTM 称之为 “SE”），慢到无法使用。如果已启用 JIT，应用会自动使用较快的引擎。
* **启用 JIT。** 用 [StikDebug](https://github.com/StikDebug/StikDebug#how-to-enable-jit) 可以直接在手机上完成：安装后，在它的设置里配对手机（iOS 27 起不需要电脑），并设置本地回环 VPN。然后在 Droidmony 里点“用StikDebug启用JIT”，StikDebug 会重新打开 Droidmony，显示 JIT 已启用后，尽快点“启动”。iOS 26 起，引擎要靠 StikDebug 为 UTM 准备的脚本 `legacy.js` 来准备内存：用按钮启动会自动选好；如果从 StikDebug 的应用列表启动，需要在那里手动指定。每次重新打开应用都要重做一次；Droidmony 必须用开发证书签名（带 `get-task-allow`），SideStore、AltStore、Sideloadly 都是这样。
* **在 LiveContainer 里运行**（还没有试过）：请单独打开 Droidmony，不要用多任务窗口；不要打开“以 JIT 启动”，或在那里选择脚本 `legacy.js`，`universal.js` 不适用于这个引擎。[LiveContainer-Ultimate](https://github.com/123huaiyy/LiveContainer-Ultimate) 内置了 StikDebug，点同一个按钮就会使用它。如果提示 ``missing field `public_key` ``，说明配对文件是旧格式（Lockdown），请在它的设置里重新配对手机。
* **首次启动最慢**，因为 HarmonyOS 要在这时安装自带的应用。默认跳过 200 个中的约一半（相机、电话、信息、应用市场、语音助手、运动健康、游戏等），它们大多本来就无法在这里使用；需要的话，可在“设置 › 安装HarmonyOS的全部应用”中打开，清除数据后重新启动即可。
* **虚拟机内的时间走得比较慢。** HarmonyOS 会结束响应超时的服务，速度太慢时会不断重启。因此虚拟机的时钟按处理器速度放慢到真实时间的 1/2 至 1/12，动画也会相应变慢；日期、时间和声音不受影响。可在设置中修改。
* **内存。** 占用过多内存的应用会被 iOS 结束。可用内存不足约 2.7 GB 时，虚拟机的内存会放进文件，速度更慢。IPA 中申请了 `increased-memory-limit` 权限，是否生效取决于签名方式。
* **画面由处理器绘制**（Mesa 的 lavapipe），虚拟机用不到手机的 GPU。因此关闭了页面切换动画。
* **没有的功能：** 相机、麦克风、视频解码、SIM 卡、电脑版固件、多个容器、在应用里安装 HAP。
* 只支持 Pura 70 Pro+ 的固件，约占 8 GB；应用要求 9.5 GB 可用空间，其中包括 HarmonyOS 的数据。
* **已知问题：** 部分图标会显示为深色方块，例如设置向导按钮两侧的图标。

## 安装

[Releases](../../../releases) 里的 IPA **没有签名**，需要 iOS 16 或更高版本。请用 SideStore、AltStore、Sideloadly 或自己的证书签名安装。免费 Apple ID 的签名有效期为 7 天。

1. 打开 Droidmony 下载固件（直接来自 HUAWEI 服务器，7 GB），或选择已有的完整固件包。完成前请保持应用在前台。
2. 接上充电器，点“启动”，并保持应用在前台。
3. 三指从顶部下滑可打开菜单：电源键、音量键、键盘、日志、关机。

## 构建

全部由 `.github/workflows/ios.yml` 完成：虚拟机部分在 Linux 上构建，应用在 macOS 上构建。各步骤和内部结构见[英文版](ios.md#building)。
