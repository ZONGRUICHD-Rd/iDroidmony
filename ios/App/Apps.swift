// Which of HarmonyOS' own apps are installed: some of them HarmonyOS or its setup guide needs, about a hundred are the user's choice. ios/guest/apps.h knows the kinds and does it; here is the choice, its page, and what the apps are called.
import SwiftUI

struct App1: Identifiable { let id: String /* its folder in the firmware */, name: String; var usual = false }
struct Shelf: Identifiable { let id: String, note: String, apps: [App1] }

/// The user's choice. As text: "all" or "few" for what it does not name, then "+NAME" or "-NAME" a line.
struct Choice: Equatable {
    var all = false, named: [String: Bool] = [:]
    init(all: Bool = false) { self.all = all }
    init(_ s: String) { for l in s.split(separator: "\n") { if l == "all" { all = true } else if l.hasPrefix("+") { named[String(l.dropFirst())] = true } else if l.hasPrefix("-") { named[String(l.dropFirst())] = false } } }
    func has(_ a: App1) -> Bool { named[a.id] ?? (all || a.usual) }
    mutating func set(_ l: [App1], _ on: Bool) { for a in l { named[a.id] = on } }
    /// Each app is named, so that a later version, with other usual ones, removes nothing by itself.
    func text(_ l: [App1]) -> String { ([all ? "all" : "few"] + l.map { (has($0) ? "+" : "-") + $0.id }.sorted()).joined(separator: "\n") + "\n" }
}

enum Apps {
    private static var d: UserDefaults { .standard }
    /// Each HarmonyOS has its own. nil: nothing was chosen, it gets the usual ones.
    static func chosen(_ box: Int) -> String? { moved; return d.string(forKey: "apps-\(box)") }
    static func choose(_ box: Int, _ c: Choice) { d.set(c.text(known), forKey: "apps-\(box)") }
    /// What HarmonyOS has made of it; nil before its first desktop, or if it was started with an earlier version only.
    static func there(_ box: Int) -> String? { moved; return d.string(forKey: "apps-there-\(box)") }
    static func done(_ box: Int, _ s: String) { d.set(s, forKey: "apps-there-\(box)") }
    static func forget(_ box: Int, choice: Bool) { d.removeObject(forKey: "apps-there-\(box)"); if choice { d.removeObject(forKey: "apps-\(box)") } }
    /// Until 0.1.3 test 8 there was only a switch for all of them, and a button that removed them again.
    private static let moved: Void = { let all = d.bool(forKey: "allApps"), trim = d.bool(forKey: "trim"); for b in Boxes.all where (all || trim) && d.string(forKey: "apps-\(b)") == nil { d.set((all ? Choice(all: true) : Choice()).text(known), forKey: "apps-\(b)"); if Files.has(Files.data(b)) { d.set("all\n", forKey: "apps-there-\(b)") } }; d.removeObject(forKey: "allApps"); d.removeObject(forKey: "trim") }()

    /// What the firmware has, as the machine has told ("NAME:1" usual, "NAME:2" not); empty before the first start.
    static var offer: [String: Bool] { get { d.dictionary(forKey: Boxes.kind.mark + "offer") as? [String: Bool] ?? [:] } set { let k = Boxes.kind.mark + "offer"; if newValue.isEmpty { d.removeObject(forKey: k) } else { d.set(newValue, forKey: k) } } }
    static func offered(_ s: String) { var o: [String: Bool] = [:]; for w in s.split(separator: " ") { let p = w.split(separator: ":"); if p.count == 2, p[0].count < 100 { o[String(p[0])] = p[1] == "1" } }; if !o.isEmpty, o != offer { offer = o } }
    /// The shelves with what this firmware has; what nobody has given a name yet stands on the last one.
    static var shelves: [Shelf] { let o = offer; if o.isEmpty { return catalog }; let have = Set(catalog.flatMap { $0.apps.map(\.id) }), rest = o.keys.filter { !have.contains($0) }.sorted { $0.lowercased() < $1.lowercased() }
        return (catalog.map { s in Shelf(id: s.id, note: s.note, apps: s.apps.filter { o[$0.id] != nil }) } + [Shelf(id: t("Others in this firmware", "固件中的其他应用"), note: t("iOSmony has no names for these; the firmware's own are shown.", "iOSmony没有收录这些应用的中文名，显示的是固件里的名字。"), apps: rest.map { App1(id: $0, name: $0, usual: o[$0] ?? false) })]).filter { !$0.apps.isEmpty } }
    static var known: [App1] { shelves.flatMap(\.apps) }

    private static func a(_ id: String, _ en: String, _ zh: String, usual: Bool = false) -> App1 { App1(id: id, name: t(en, zh), usual: usual) }
    static let catalog: [Shelf] = [
        Shelf(id: t("Usual", "常用"), note: t("Installed unless you switch them off. Other apps use Files to open and save things.", "默认安装。其他应用打开和保存文件时会用到“文件管理”，建议保留。"), apps: [
            a("HmFiles", "Files", "文件管理", usual: true), a("AppCalendar", "Calendar", "日历", usual: true), a("Clock", "Clock", "时钟", usual: true), a("Calculator", "Calculator", "计算器", usual: true), a("Camera", "Camera", "相机", usual: true), a("HwVideoPlayer", "Video player", "视频播放器", usual: true)]),
        Shelf(id: t("Apps and shops", "应用与内容"), note: t("AppGallery and what needs a HUAWEI service may refuse to work here.", "应用市场等依赖华为服务的应用，在这里可能无法正常使用。"), apps: [
            a("AppGallery", "AppGallery", "应用市场"), a("AtomicServiceDistributeEngine", "Atomic services", "元服务分发"), a("MusicService", "Music service", "音乐服务"), a("GameService", "Game service", "游戏服务"), a("QuickGameEngine", "Quick games", "快游戏引擎"), a("HealthCore", "Health", "运动健康服务"), a("HmCloudDrive", "Cloud drive", "云空间"), a("CloudShare", "Cloud sharing", "云共享"), a("ScreenRecorder", "Screen recorder", "屏幕录制"), a("HiSearch", "Search", "搜索"), a("FusionSearchService", "Search service", "融合搜索服务"), a("MyFamily", "My family", "我的家庭"), a("ParentControl", "Parental control", "家长控制"), a("Animatronix", "Animatronix", "Animatronix"), a("SuperLauncher", "Super launcher", "SuperLauncher")]),
        Shelf(id: t("Phone and messages", "电话与信息"), note: t("There is no SIM card in the virtual machine: calls and text messages do not work.", "虚拟机里没有SIM卡，装了也不能打电话、收发短信。"), apps: [
            a("Contacts", "Contacts", "联系人"), a("CallUI", "Calls", "通话界面"), a("CallSetting", "Call settings", "通话设置"), a("CallRecorder", "Call recorder", "通话录音"), a("CallAIService", "Calls with AI", "AI通话"), a("newcallingdcsdk", "New calling", "新通话"), a("MeeTimeService", "MeeTime", "畅连服务"), a("Mms", "Messages", "信息"), a("SmartMmsService", "Smart messages", "智能信息"), a("SpamShield", "Spam shield", "骚扰拦截"), a("NumberIdentity", "Number identity", "号码识别"), a("SimCardManagement", "SIM cards", "SIM卡管理"), a("eSIM", "eSIM", "eSIM"), a("SkyTone", "SkyTone", "天际通"), a("CellBroadcast", "Cell broadcast", "小区广播"), a("EmergencyCommunication", "Emergency communication", "紧急通信")]),
        Shelf(id: t("Assistant and AI", "语音助手与AI"), note: t("They run in the background all the time and make the phone hotter.", "会一直在后台运行，更占性能，也更容易发热。"), apps: [
            a("HwHmosVAssistant", "Voice assistant", "语音助手"), a("Intelligent", "Intelligent", "智慧服务"), a("IntelligentScene", "Scenes", "情景智能"), a("AILifeSvc", "AI life", "智慧生活服务"), a("AiDispatchService", "AI dispatch", "AI调度服务"), a("HwAIEngine", "AI engine", "AI引擎"), a("ECAEngine", "ECA engine", "ECA引擎"), a("AppAssistant", "App assistant", "应用助手"), a("FeatureAdvisor", "Feature advisor", "功能推荐"), a("AirTouchService", "Air gestures", "隔空手势"), a("HwMotionGesture", "Motion gestures", "动作手势")]),
        Shelf(id: t("Other devices", "互联与配件"), note: t("Most need Bluetooth, NFC or a HUAWEI device, which the virtual machine cannot reach.", "大多需要蓝牙、NFC或其他华为设备，虚拟机连接不到这些硬件。"), apps: [
            a("SuperDevice", "Super device", "超级终端"), a("HuaweiShare", "Huawei Share", "华为分享"), a("HuaweiCast", "Cast", "华为投屏"), a("HwProjectMenu", "Projection menu", "投屏菜单"), a("OneHopSvcHost", "OneHop", "碰一碰"), a("DeviceCollaborationHap", "Device collaboration", "设备协同"), a("DeviceInterconnectivity", "Device links", "设备互联"), a("CollaborationAnimationEffect", "Collaboration effects", "协同动画"), a("FindNetworkUI", "Find a network", "查找网络"), a("HiCar", "HiCar", "HiCar"), a("CarDistributedAssistant", "Car assistant", "车载助手"), a("CarRescueAssist", "Car rescue", "车辆救援"), a("CarSatelliteAssistant", "Car satellite", "车载卫星助手"), a("PCAccessoryManager", "PC accessories", "电脑配件"), a("AudioAccessoryManager", "Audio accessories", "音频配件"), a("HwGlassesService", "Glasses", "智能眼镜服务"), a("HwStylusFeature", "Stylus", "手写笔"), a("HwDac", "HwDac", "HwDac"), a("Spooler", "Printing", "打印服务")]),
        Shelf(id: t("Payment", "支付与钱包"), note: t("They need the security chip of a HUAWEI phone; payments do not work here.", "需要华为手机的安全芯片，在这里无法支付。"), apps: [
            a("WalletService", "Wallet", "钱包服务"), a("PaymentService", "Payment", "支付服务"), a("HwQuickPay", "Quick pay", "快捷支付"), a("IAPService", "In-app purchases", "应用内支付"), a("PaymentPromotionHsp", "Payment offers", "支付优惠组件"), a("InvoiceService", "Invoices", "发票服务")]),
        Shelf(id: t("Services and components", "系统服务与组件"), note: t("Have no icon on the desktop as a rule. Leave them off unless an app asks for one.", "一般没有桌面图标。没有特别需要时，建议不装。"), apps: [
            a("HwMapKit", "Map service", "地图服务"), a("HelpFeedback", "Help and feedback", "帮助与反馈"), a("HwBetaClub", "Beta club", "公测服务"), a("OUC", "System update", "系统更新"), a("MigrateClient", "Move to a new phone", "数据迁移"), a("Restores", "Restore", "恢复服务"), a("Ads", "Ads", "广告服务"), a("AdsServiceHsp", "Ads component", "广告组件"), a("HiviewCare", "Diagnosis", "设备诊断"), a("HiViewX", "HiViewX", "HiViewX"), a("HwMMITest", "Hardware test", "硬件测试"), a("HwServiceAccess", "Service access", "服务接入"), a("AutoRegService", "Registration", "自动注册服务"), a("ArkWebCoreLegacy", "Older web engine", "旧版网页内核"), a("HiPreviewExt", "Preview", "预览扩展"), a("HSDRFwk", "HSDRFwk", "HSDRFwk"), a("BRID", "BRID", "BRID"), a("MSPES", "MSPES", "MSPES"), a("PenglaiModeAssistant", "PenglaiModeAssistant", "PenglaiModeAssistant")])]
}

struct AppsPage: View {
    @Environment(\.dismiss) private var dismiss; private let box = Settings.box, shelves = Apps.shelves, all = Apps.known, before: Choice, there: Choice?
    @State private var c: Choice; @State private var find = ""; @State private var sure = false; @State private var open: Set<String> = [Apps.shelves.first?.id ?? ""]
    init() { let b = Settings.box, was = Apps.chosen(b).map { Choice($0) } ?? Choice(); before = was; _c = State(initialValue: was); there = Files.has(Files.data(b)) ? Apps.there(b).map { Choice($0) } ?? Choice() : nil }
    private var many: Int { all.filter(c.has).count }
    private var fresh: [App1] { there.map { h in all.filter { c.has($0) && !h.has($0) } } ?? [] }; private var gone: [App1] { there.map { h in all.filter { !c.has($0) && h.has($0) } } ?? [] }
    private var changed: Bool { c.text(all) != before.text(all) }
    var body: some View { NavigationStack { List {
        if find.isEmpty { Section {
            HStack { Text(t("Chosen", "已选")); Spacer(); Text("\(many) / \(all.count)").font(.body.monospacedDigit()).foregroundColor(.secondary) }
            HStack(spacing: 8) { preset(t("Usual", "推荐"), Choice()); preset(t("Least", "精简"), { var x = Choice(); x.set(all, false); return x }()); preset(t("All", "全部"), Choice(all: true)) }
            if there != nil, !fresh.isEmpty || !gone.isEmpty { VStack(alignment: .leading, spacing: 4) { if !fresh.isEmpty { Label(t("\(fresh.count) are added at the next start", "下次启动时安装\(fresh.count)个"), systemImage: "plus.circle").foregroundColor(.green) }; if !gone.isEmpty { Label(t("\(gone.count) are removed at the next start, with their data", "下次启动时移除\(gone.count)个，其数据也会删除"), systemImage: "minus.circle").foregroundColor(.orange) } }.font(.footnote) }
        } footer: { Text(t("What HarmonyOS itself needs is always installed. The fewer apps, the quicker the first start and the cooler the phone; with all of them everything gets slower. Counts from the next start of “\(Boxes.name(box))”. What you have installed yourself is not touched.", "HarmonyOS必需的系统应用始终会安装，不在此列。装得越少，首次启动越快，手机也越凉；全部安装会让整个系统变慢。对“\(Boxes.name(box))”生效，下次启动时执行；你自己安装的应用不受影响。") + (Apps.offer.isEmpty ? t(" After the first start, further apps of the firmware may be listed here.", "首次启动后，这里可能还会列出固件中的其他应用。") : "")) } }
        ForEach(shelves) { s in let l = s.apps.filter { find.isEmpty || $0.name.localizedCaseInsensitiveContains(find) || $0.id.localizedCaseInsensitiveContains(find) }; if !l.isEmpty { Section {
            if find.isEmpty { Button { withAnimation { if open.remove(s.id) == nil { open.insert(s.id) } } } label: { HStack { Text(s.id).font(.headline).foregroundColor(.primary); Spacer(); Text("\(l.filter(c.has).count) / \(l.count)").font(.footnote.monospacedDigit()).foregroundColor(.secondary); Image(systemName: open.contains(s.id) ? "chevron.up" : "chevron.down").font(.footnote).foregroundColor(.secondary) }.contentShape(Rectangle()) } }
            if !find.isEmpty || open.contains(s.id) { ForEach(l) { a in Toggle(isOn: Binding(get: { c.has(a) }, set: { c.set([a], $0) })) { VStack(alignment: .leading, spacing: 1) { Text(a.name); if a.name != a.id { Text(a.id).font(.caption).foregroundColor(.secondary) } } } }
                if find.isEmpty, l.count > 1 { let on = l.allSatisfy(c.has); Button(on ? t("None of these", "全部不选") : t("All of these", "全部选中")) { c.set(l, !on) }.font(.subheadline) } }
        } footer: { if find.isEmpty { Text(s.note) } } } }
        if !find.isEmpty, !all.contains(where: { $0.name.localizedCaseInsensitiveContains(find) || $0.id.localizedCaseInsensitiveContains(find) }) { Text(t("Not found. What HarmonyOS needs is always installed and not listed.", "没有找到。系统必需的应用始终会安装，不在列表中。")).font(.footnote).foregroundColor(.secondary) }
        }.searchable(text: $find, placement: .navigationBarDrawer(displayMode: .always), prompt: t("Search", "搜索应用")).navigationTitle(t("Preinstalled apps", "预装应用")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("Cancel", "取消")) { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button(t("Save", "保存")) { if gone.isEmpty || !changed { save() } else { sure = true } } } }
        .confirmationDialog(t("Remove \(gone.count) apps with their data at the next start?", "下次启动时移除\(gone.count)个应用及其数据？") + "\n" + gone.prefix(8).map(\.name).joined(separator: t(", ", "、")) + (gone.count > 8 ? "…" : ""), isPresented: $sure, titleVisibility: .visible) { Button(t("Remove at the next start", "下次启动时移除"), role: .destructive, action: save); Button(t("Cancel", "取消"), role: .cancel) {} }
        }.interactiveDismissDisabled(changed) }
    private func save() { if changed { Apps.choose(box, c) }; dismiss() }
    private func preset(_ n: String, _ x: Choice) -> some View { let on = all.allSatisfy { x.has($0) == c.has($0) } && x.all == c.all; let b = Button { withAnimation { c = x } } label: { Text(n).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity) }.buttonBorderShape(.capsule).accessibilityAddTraits(on ? .isSelected : []); return Group { if on { b.buttonStyle(.borderedProminent) } else { b.buttonStyle(.bordered) } } }
}
