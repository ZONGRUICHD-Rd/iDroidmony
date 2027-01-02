// The settings. In front what most people want to change, behind it what is for trying out.
import SwiftUI

struct SettingsPage: View {
    @AppStorage("cool") var cool = false; @AppStorage("width") var width = 0; @AppStorage("desk") var desk = 600; @AppStorage("fps") var fps = 0; @AppStorage("moves") var moves = 1; @AppStorage("glass") var glass = 1; @AppStorage("graphics") var graphics = 1; @AppStorage("noJit") var noJit = false; @AppStorage("box") var box = 0; @AppStorage("light") var light = true; @AppStorage("turns") var turns = 1; @AppStorage("noCamera") var noCamera = false; @AppStorage("news") var news = true
    private var pc: Bool { Boxes.kind(box) == .pc }
    var body: some View { Form {
        Section {
            Picker(selection: Binding(get: { width > 0 ? width : Settings.width }, set: { width = $0 })) { ForEach([360, 480, 600, 720, 1080], id: \.self) { Text("\($0)") } } label: { Entry("rectangle.expand.diagonal", .blue, pc ? t("Height", "画面高度") : t("Width", "画面宽度")) }
            if pc { Picker(selection: $desk) { Text(t("Large", "大字")).tag(480); Text(t("Usual", "标准")).tag(600); Text(t("Much room", "宽敞")).tag(720); Text(t("Most room", "最宽敞")).tag(840) } label: { Entry("macwindow", .blue, t("Size of the desktop", "桌面大小")) } }
            Picker(selection: Binding(get: { Settings.fps }, set: { fps = $0 })) { ForEach([30, 60, 120].filter { $0 <= (Settings.cool ? 60 : Settings.panel) }, id: \.self) { Text("\($0)") } } label: { Entry("speedometer", .blue, t("Pictures per second", "每秒帧数")) }
            if Engine.has(.jit), graphics != 0, !noJit {
                Toggle(isOn: Binding(get: { moves != 0 }, set: { moves = $0 ? 1 : 0 })) { Entry("sparkles", .purple, t("Animations", "动画效果")) }
                Picker(selection: $glass) { Text(t("Full", "完整")).tag(0); Text(t("As on the Pura 70", "与Pura 70相同")).tag(1); Text(t("Least, quickest", "最少（最快）")).tag(2) } label: { Entry("drop.fill", .cyan, t("HarmonyOS' glass", "HarmonyOS的玻璃效果")) } }
        } header: { Text(t("Screen", "屏幕")) } footer: { Text(t("Counts from the next start. The smaller the number, the quicker and cooler.", "下次启动时生效。数值越小，越流畅，手机也越凉。")) }
        Section { Toggle(isOn: $cool) { Entry("thermometer.medium", .orange, t("Keep the phone cool", "降低发热")) } } footer: { Text(t("60 pictures in a second at most, and the virtual machine leaves more to the phone's efficient cores: less heat, a longer battery, a little less speed. When the phone gets hot the engine does the same by itself, without touching the pictures per second.", "最多每秒60帧，并让虚拟机更多使用手机的节能核心：发热和耗电更少，速度略慢。手机过热时，引擎会自动改用节能核心，但不会改变帧数。")) }
        Section { Toggle(isOn: $light) { Entry("sun.max.fill", .yellow, t("One brightness for both", "与手机共用亮度")) }; Toggle(isOn: Binding(get: { turns != 0 }, set: { turns = $0 ? 1 : 0 })) { Entry("rotate.right.fill", .green, t("Turn with the phone", "随手机旋转")) }; Toggle(isOn: Binding(get: { !noCamera }, set: { noCamera = !$0 })) { Entry("camera.fill", .gray, t("Camera", "相机")) } } header: { Text(t("The phone's parts", "手机硬件")) } footer: { Text(t("Vibration, motion sensors, flashlight and microphone work by themselves.", "振动、运动传感器、手电筒和麦克风会自动可用。")) }
        Section {
            NavigationLink { DevicePage().environment(\.pushed, true) } label: { Entry("iphone", .indigo, t("Device", "设备信息")) }
            NavigationLink { StoragePage().environment(\.pushed, true) } label: { Entry("internaldrive.fill", .gray, t("Storage", "存储空间")) }
            NavigationLink { ExpertPage().environment(\.pushed, true) } label: { Entry("wrench.and.screwdriver.fill", .gray, t("Advanced", "高级")) } }
        Section { Toggle(isOn: $news) { Entry("bell.badge.fill", .red, t("Tell about new versions", "有新版本时提醒")) } }
    }.modifier(Close(n: t("Settings", "设置"))) }
}

/// What HarmonyOS takes itself for.
struct DevicePage: View {
    @AppStorage("name") var name = ""; @AppStorage("model") var model = ""; @AppStorage("serial") var serial = ""
    var body: some View { Form { Section { field(t("Name", "名称"), "HarmonyOS", $name); field(t("Model", "型号"), Boxes.kind == .pc ? "HAD-W24" : "HBN-AL00", $model).textInputAutocapitalization(.characters); field(t("Serial number", "序列号"), t("Automatic", "自动"), $serial).textInputAutocapitalization(.characters) } footer: { Text(t("What HarmonyOS shows about this phone. Empty: as the firmware has it. Counts from the next start.", "HarmonyOS里显示的手机信息，留空则使用固件自带的内容。下次启动时生效。")) } }.autocorrectionDisabled().modifier(Close(n: t("Device", "设备信息"))) }
    private func field(_ n: String, _ hint: String, _ v: Binding<String>) -> some View { HStack { Text(n); TextField(hint, text: v).multilineTextAlignment(.trailing).foregroundColor(.secondary) } }
}

struct StoragePage: View {
    @EnvironmentObject var s: Setup; @State private var erase = false; @State private var remove = false; @State private var now = 0
    private func line(_ a: String, _ b: Int64) -> some View { HStack { Text(a); Spacer(); Text(size(b)).foregroundColor(.secondary).monospacedDigit() } }
    var body: some View { Form {
        Section { line(t("HarmonyOS itself", "HarmonyOS系统"), Firmware.wanted.reduce(0) { $0 + Files.taken(Files.image($1)) }); line(t("Apps and data", "应用和数据"), Files.taken(Files.data)); line(t("Free on the phone", "手机可用空间"), Files.free) }.id(now)
        Section { Button(t("Erase HarmonyOS' data", "清除HarmonyOS数据"), role: .destructive) { erase = true }.disabled(s.busy).confirmationDialog(t("Erase all apps and data in HarmonyOS?", "清除HarmonyOS中的所有应用和数据？"), isPresented: $erase, titleVisibility: .visible) { Button(t("Erase", "清除"), role: .destructive) { s.erase(); now += 1 }; Button(t("Cancel", "取消"), role: .cancel) {} } } footer: { Text(t("HarmonyOS begins anew at the next start; the firmware stays.", "下次启动时HarmonyOS会从头开始，固件会保留。")) }
        Section { Button(t("Remove HarmonyOS", "删除HarmonyOS"), role: .destructive) { remove = true }.disabled(s.busy).confirmationDialog(t("Remove HarmonyOS with all its data?", "删除HarmonyOS及其所有数据？"), isPresented: $remove, titleVisibility: .visible) { Button(t("Remove", "删除"), role: .destructive) { s.remove(); now += 1 }; Button(t("Cancel", "取消"), role: .cancel) {} } } footer: { Text(t("Only what is for the \(Boxes.kind == .pc ? "computer" : "phone"); the firmware has to be downloaded again then.", "只删除\(Boxes.kind.name)，删除后需要重新下载固件。")) }
    }.modifier(Close(n: t("Storage", "存储空间"))) }
}

struct ExpertPage: View {
    @AppStorage("memory") var memory = 0; @AppStorage("stored") var stored = 0; @AppStorage("cores") var cores = 0; @AppStorage("slow") var slow = 0; @AppStorage("graphics") var graphics = 1; @AppStorage("noJit") var noJit = false; @AppStorage("noFilm") var noFilm = false; @AppStorage("oldDrivers") var old = false
    var body: some View { Form {
        if Engine.has(.jit) { Section { Picker(t("Drawing", "图形绘制"), selection: $graphics) { Text(t("Metal: MoltenVK", "Metal：MoltenVK")).tag(1); Text(t("Metal: KosmicKrisp, a trial", "Metal：KosmicKrisp（试验）")).tag(2); Text(t("Processors, slow", "处理器（较慢）")).tag(0) } } footer: { Text(t("Where HarmonyOS does not start or shows faults with Metal, let the processors draw.", "如果使用Metal时HarmonyOS无法启动或画面异常，请改用处理器绘制。")) } }
        Section { Picker(t("Memory", "内存"), selection: $memory) { Text(t("Automatic", "自动")).tag(0); ForEach([2048, 3072, 4096, 6144, 8192], id: \.self) { Text("\($0 / 1024) GB").tag($0) } }; if !Engine.has(.jit) || noJit { Picker(t("Memory in a file", "用文件作内存"), selection: $stored) { Text(t("If needed", "需要时")).tag(0); Text(t("Always", "始终")).tag(1); Text(t("Never", "从不")).tag(2) } } } footer: { Text(!Engine.has(.jit) || noJit ? t("iOS ends apps that take too much memory. Memory in a file does not count, but it is slower and writes a lot to the phone's storage.", "占用内存过多的应用会被iOS结束。用文件作内存不计入限额，但速度更慢，并会大量写入存储。") : t("iOS ends apps that take too much memory. Automatic lowers the amount after a run that iOS ended.", "占用内存过多的应用会被iOS结束。“自动”会在被iOS结束运行后自动降低分配的内存。")) }
        Section { Picker(t("Processor cores", "处理器核心"), selection: $cores) { Text(t("Automatic", "自动")).tag(0); ForEach([1, 2, 4, 6, 8], id: \.self) { Text("\($0)").tag($0) } }; Picker(t("Time in HarmonyOS", "HarmonyOS内的时间"), selection: $slow) { Text(t("Automatic", "自动")).tag(0); Text(t("Real", "真实速度")).tag(1); ForEach([2, 3, 4, 6, 8, 12], id: \.self) { Text("1/\($0)").tag($0) } }; if Engine.has(.jit) { Toggle(t("Never use JIT", "不使用JIT"), isOn: $noJit) } } footer: { Text(t("HarmonyOS ends what does not answer in time; so that it does not take slowness for a fault, time runs slower for it.", "HarmonyOS会结束响应超时的程序，为避免把缓慢误判为故障，虚拟机内的时间会走得慢一些。")) }
        Section { Toggle(t("Films with the video chip", "用视频芯片解码"), isOn: Binding(get: { !noFilm }, set: { noFilm = !$0 })); Toggle(t("Older drivers", "使用旧版驱动"), isOn: $old) } footer: { Text(t("With the older drivers there are no vibration, sensors, flashlight or microphone; iOSmony takes them by itself when HarmonyOS does not get to its desktop.", "旧版驱动不支持振动、传感器、手电筒和麦克风；如果HarmonyOS进不了桌面，iOSmony会自动改用旧版驱动。") + " " + t("All of this counts from the next start.", "本页设置均在下次启动时生效。")) }
    }.modifier(Close(n: t("Advanced", "高级"))) }
}
