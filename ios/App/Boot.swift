// While HarmonyOS starts: how far it is, by what the machine tells every few seconds (ios/guest/host.cc, "boot" and "apps"), and what to do when it does not get on.
import SwiftUI

/// What is known of the start. Apart from Machine, so that only this text is drawn anew each second.
final class Boot: ObservableObject {
    @Published var seconds = 0; @Published var apps = 0; @Published var all = 0; @Published var had = 0 /* apps that were there when the start began */; @Published var installs = -1 /* not known yet; 0: an ordinary start, 1: the first, 2: the apps left out before are added, 3: the additional ones are removed */; @Published var programs = 0; @Published var busy = 0; @Published var desktop = false; @Published var cleaned = false
    @Published var slowly = false // without JIT
    @Published var stuck: String? // it hangs, though it was started anew twice: the programs that crashed
    @Published private(set) var quiet = 0 // seconds since the machine has said something. Counted, not measured: iOS lets the app sleep in the background
    func tick() { seconds += 1; quiet += 1 }
    func heard() { quiet = 0 }
    var time: String { seconds < 3600 ? String(format: "%d:%02d", seconds / 60, seconds % 60) : String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
    /// The state's own words, or what is being done, as soon as the services run.
    func title(_ s: String) -> String { if programs == 0 { return s }; if desktop || (1 ... 2).contains(installs) && all > 0 && apps >= all { return t("Preparing the desktop", "正在准备桌面") }; if apps == 0 { return t("Starting HarmonyOS' services", "正在启动系统服务") }; if installs == 0 { return t("HarmonyOS is starting", "HarmonyOS正在启动") }; if installs == 3 { return t("Removing the additional apps (\(apps) are there)", "正在移除多余的应用（还有\(apps)个）") }; if installs == 2 && apps <= had { return t("Looking for missing apps (\(apps) are there)", "正在检查缺少的应用（已有\(apps)个）") }; if installs == 1 && apps <= had { return t("Starting HarmonyOS' services (\(apps) of about \(all) apps are there)", "正在启动系统服务（已有\(apps)/\(all)个应用）") }; return t("Installing apps: \(apps) of about \(all)", "正在安装应用：\(apps)/\(all)（约）") }
    var trouble: String? {
        if let c = stuck { return t("The start does not get on, though it was tried again. Close iDroidmony, open it with JIT and start once more. If that does not help either, please report it with the logs.", "已自动重试，但启动仍然没有进展。请关闭iDroidmony，启用JIT后重新启动。如果还是不行，请附上日志反馈给我们。") + (c.isEmpty ? "" : "\n" + t("Crashed: ", "崩溃的程序：") + c) }
        if slowly { return t("JIT is off: this takes hours, and may never end. Close iDroidmony, switch JIT on, then tap Start.", "JIT未启用：启动要花几个小时，也可能一直完成不了。请关闭iDroidmony，启用JIT后再点“启动”。") }
        if quiet > 180 { return t("The virtual machine has not said anything for \(quiet / 60) minutes. Close iDroidmony and start again; if that does not help, please report it with the logs.", "虚拟机已经\(quiet / 60)分钟没有回应。请关闭iDroidmony后重新启动；如果还是不行，请附上日志反馈给我们。") }
        return nil }
}

struct Starting: View {
    let words, again: String; @ObservedObject var boot: Boot; let logs, close: () -> Void
    var body: some View { VStack(spacing: 12) {
        ProgressView().tint(.white); Text(boot.title(words)).font(.headline).foregroundColor(.white).multilineTextAlignment(.center)
        if (1 ... 2).contains(boot.installs), boot.apps > 0, boot.apps < boot.all { ProgressView(value: Double(boot.apps), total: Double(boot.all)).tint(.white).frame(maxWidth: 220) }
        Text(boot.time + (boot.programs == 0 ? "" : " · " + t("\(boot.programs) programs", "\(boot.programs)个程序") + " · " + t("processors \(boot.busy) %", "处理器\(boot.busy)%"))).font(.footnote.monospacedDigit()).foregroundColor(.gray)
        if let e = boot.trouble { Text(e).font(.footnote).foregroundColor(.orange).multilineTextAlignment(.center).frame(maxWidth: 320); HStack { Button(t("Logs", "日志"), action: logs).buttonStyle(.bordered); Button(t("Close iDroidmony", "关闭iDroidmony"), action: close).buttonStyle(.borderedProminent) } }
        else { Text(boot.cleaned ? t("The last first start was broken off, so HarmonyOS begins anew. Please leave the app open until the desktop is there.", "上次的首次启动没有完成，正在重新开始。请让应用保持打开，直到出现桌面。") : !again.isEmpty ? again : boot.installs < 0 ? "" : boot.installs == 0 ? t("The apps are installed already.", "应用已经安装好，不需要重新安装。") : boot.installs == 3 ? t("HarmonyOS removes the additional apps. This happens once. Leave the app open.", "HarmonyOS正在移除多余的自带应用。只需一次，请让应用保持打开。") : boot.installs == 2 ? t("HarmonyOS adds the apps that were left out. This happens once and takes long. Leave the app open.", "正在补装之前没有安装的应用。只需一次，但耗时较长，请让应用保持打开。") : t("The first start takes long: HarmonyOS installs its own apps once its services run. Leave the app open.", "首次启动耗时较长：系统服务启动后，HarmonyOS会安装自带的应用。请让应用保持打开。")).font(.footnote).foregroundColor(.gray).multilineTextAlignment(.center).frame(maxWidth: 300) }
    }.padding().onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in boot.tick() } }
}
