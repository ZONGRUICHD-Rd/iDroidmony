// Where the app runs: by itself, or inside LiveContainer, which most people use. That decides how JIT is switched on.
import SwiftUI

enum Inside {
    enum Kind { case alone, container /* the plain LiveContainer: JIT only before the app is opened */, ultimate /* LiveContainer-Ultimate: answers our link to StikDebug itself, for the app that is running, with the script in the link */ }
    /// LiveContainer tells the apps in it where it lives itself. Ultimate has given iOS' class for extensions a few functions more.
    static var kind: Kind = getenv("LC_HOME_PATH") == nil ? .alone : (NSClassFromString("NSExtension") as? NSObject.Type)?.responds(to: NSSelectorFromString("autoStikDebugScriptForAppName:")) == true ? .ultimate : .container
    /// In one of its windows, which are extensions: there is too little memory for HarmonyOS.
    static let windowed = getenv("LP_HOME_PATH") != nil
    static let home = URL(string: "https://github.com/123huaiyy/LiveContainer-Ultimate")!, script = URL(string: "https://raw.githubusercontent.com/ZONGRUICHD-Rd/iDroidmony/main/ios/App/jit.js")!
}

/// How to switch JIT on, step by step, for the place the app runs in.
struct GuidePage: View {
    private func step(_ n: Int, _ a: String, _ b: String) -> some View { HStack(alignment: .top, spacing: 14) { Text("\(n)").font(.subheadline.bold()).foregroundColor(.white).frame(width: 26, height: 26).background(blue, in: Circle()); VStack(alignment: .leading, spacing: 3) { Text(a).font(.subheadline.bold()); Text(b).font(.subheadline).foregroundColor(.secondary) } }.padding(.vertical, 2).accessibilityElement(children: .combine) }
    var body: some View { Form {
        Section { Text(t("JIT lets an app run code it has just made. HarmonyOS needs it to be fast enough, and iOS only allows it with the help of a debugger such as StikDebug. It has to be switched on each time the app is opened.", "JIT让应用可以运行自己刚生成的代码。HarmonyOS要靠它才跑得动，而iOS只在有StikDebug这类调试器帮忙时才允许。每次重新打开应用，都要启用一次。")).font(.subheadline) }
        switch Inside.kind {
        case .ultimate: Section { step(1, t("Pair once", "先配对一次"), t("In LiveContainer: Settings › Performance & JIT. Pair the phone there and run the JIT test until it succeeds.", "在LiveContainer里打开“设置 › 性能与JIT中心”，配对手机，再点“测试内置JIT”，直到显示成功。")); step(2, t("Switch LocalDevVPN on", "打开LocalDevVPN"), t("It has to stay on while JIT is being switched on.", "启用JIT时需要保持连接。")); step(3, t("Come back and tap “Switch JIT on and start”", "回到这里，点“启用JIT并启动”"), t("No other StikDebug and no script are needed: iDroidmony hands its own script over.", "不用另装StikDebug，也不用选脚本，iDroidmony会自动带上自己的脚本。")) } header: { Text("LiveContainer-Ultimate") }
            Section { Link(t("Its guide to JIT", "它的JIT配置教程"), destination: URL(string: "https://github.com/123huaiyy/LiveContainer-Ultimate/blob/main/docs/JIT%E9%85%8D%E7%BD%AE%E6%95%99%E7%A8%8B.md")!) }
        case .container: Section { step(1, t("Save the script", "保存脚本"), t("Download jit.js below into the Files app.", "从下面下载jit.js，存到“文件”App。")); step(2, t("Set iDroidmony up", "设置iDroidmony"), t("In LiveContainer hold iDroidmony › Settings, switch “Launch with JIT” on and choose jit.js as its script.", "在LiveContainer里长按iDroidmony › 设置，打开“以JIT启动”，脚本选择jit.js。")); step(3, t("Open it from LiveContainer again", "从LiveContainer重新打开"), t("When it says “Ready to start”, tap Start.", "显示“可以启动”后，点“启动”。")) } header: { Text("LiveContainer") } footer: { Text(t("LiveContainer-Ultimate has StikDebug in it and needs none of these steps.", "LiveContainer-Ultimate自带StikDebug，可以省掉这些步骤。")) }
            Section { Link(t("Download jit.js", "下载jit.js"), destination: Inside.script); Link(t("Get LiveContainer-Ultimate", "获取LiveContainer-Ultimate"), destination: Inside.home) }
        case .alone: Section { step(1, t("Install StikDebug", "安装StikDebug"), t("Pair the phone in its settings and set up its loopback VPN.", "在它的设置里配对手机，并设置本地回环VPN。")); step(2, t("Tap “Switch JIT on with StikDebug”", "点“用StikDebug启用JIT”"), t("StikDebug opens iDroidmony again.", "StikDebug会重新打开iDroidmony。")); step(3, t("Tap Start", "点“启动”"), t("Soon after, while StikDebug is still at work.", "尽快点，趁StikDebug还在工作。")) } header: { Text("StikDebug") }
            Section { Link(t("Get StikDebug", "获取StikDebug"), destination: Engine.helper); Link(t("Easier: LiveContainer-Ultimate", "更省事：LiveContainer-Ultimate"), destination: Inside.home) } footer: { Text(t("Inside LiveContainer-Ultimate the firmware has to be downloaded once more: it keeps its own files.", "换到LiveContainer-Ultimate后需要重新下载一次固件，因为两边的文件不互通。")) }
        }
    }.modifier(Close(n: t("Switching JIT on", "启用JIT"))) }
}
