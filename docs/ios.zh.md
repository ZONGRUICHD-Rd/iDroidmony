# iPhone 和 iPad 上的 Droidmony

[English](ios.md)

在 Android 上其实没有虚拟机：HarmonyOS 的程序直接运行在手机自己的 Linux 内核上。iOS 没有 Linux 内核，不允许应用启动其他程序，也不运行未经签名的代码。所以 iOS 版把缺少的内核一起带上：**用 QEMU 运行一个精简的 Linux，再在里面用 Droidmony 的运行时启动 HarmonyOS**，后半部分与 Android 版相同。

```
iPhone ─ Droidmony.app (Swift) ─ QEMU ─ Linux 6.12 ─ host (ios/guest/host.cc) ─ msh ─ HarmonyOS
             画面：内存中的 VNC → Metal      触摸、按键、电量、时间：一行行文本      声音：采样 → AVAudioEngine
```

## 实际体验

@MEASURED@

* **处理器是模拟的。** iOS 只在连接调试器时允许 JIT。没有 JIT 时，QEMU 用解释方式执行 HarmonyOS 的指令（UTM 称之为 “SE”），比 Android 版慢很多倍。iOS 26 之前的系统如果已启用 JIT，应用会自动使用较快的引擎。
* **首次启动最慢**，因为 HarmonyOS 要在这时安装自带的应用。默认跳过 200 个中的约一半（相机、电话、信息、应用市场、语音助手、运动健康、游戏等），它们大多本来就无法在这里使用；需要的话，可在“设置 › 安装HarmonyOS的全部应用”中打开，清除数据后重新启动即可。
* **虚拟机内的时间走得比较慢。** HarmonyOS 会结束响应超时的服务，速度太慢时会不断重启。因此虚拟机的时钟按处理器速度放慢到真实时间的 1/2 至 1/12，启动期间再慢一倍，动画也会相应变慢；日期、时间和声音不受影响。可在设置中修改。
* **内存。** 占用过多内存的应用会被 iOS 结束。可用内存不足约 2.7 GB 时，虚拟机的内存会放进文件，速度更慢。IPA 中申请了 `increased-memory-limit` 权限，是否生效取决于签名方式。
* **画面由处理器绘制**（Mesa 的 lavapipe），虚拟机用不到手机的 GPU。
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
