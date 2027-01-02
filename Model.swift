import AppKit
import Darwin
import ServiceManagement

func key(_ name: String) -> UInt32 {
    name.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
}

func readSMC(_ name: String, _ type: String) -> Int32 {
    smcRead(key(name), key(type))
}

enum SensorGroup: String, CaseIterable, Identifiable {
    case cpu = "处理器"
    case gpu = "显卡"
    case cooling = "散热与环境"
    case battery = "电池"
    case storage = "固态硬盘"
    case board = "主板与接口"
    case enclosure = "机身与掌托"
    case other = "其他测点"
    case diagnostic = "诊断项"
    var id: String { rawValue }
}

// MacBookPro14,3 positions from iStat, with SMC temperature semantics from VirtualSMC.
// https://github.com/acidanthera/VirtualSMC/blob/master/Docs/iStat.txt
// https://github.com/acidanthera/VirtualSMC/blob/master/Docs/SMCSensorKeys.txt
let sensorCatalog: [String:(group:SensorGroup, name:String)] = [
    "TC0F":(.cpu,"CPU 芯片（校正）"), "TC0E":(.cpu,"CPU 芯片（估算）"),
    "TC0P":(.cpu,"CPU 邻近"), "TCXC":(.cpu,"CPU PECI"),
    "TCSA":(.cpu,"CPU 系统代理"),
    "TC1C":(.cpu,"CPU 核心 1"), "TC2C":(.cpu,"CPU 核心 2"),
    "TC3C":(.cpu,"CPU 核心 3"), "TC4C":(.cpu,"CPU 核心 4"),
    "TCGC":(.gpu,"Intel 集成显卡"), "TG0D":(.gpu,"Radeon 独显芯片"),
    "TG0F":(.gpu,"独显芯片（校正）"), "TG0P":(.gpu,"独显邻近"),
    "TGDD":(.gpu,"AMD Radeon 显卡"), "TGVP":(.gpu,"独显显存邻近"),
    "TA0V":(.cooling,"环境温度（估算）"), "TaLC":(.cooling,"左侧气流"),
    "TaRC":(.cooling,"右侧气流"), "Th1H":(.cooling,"右侧散热鳍片"),
    "Th2H":(.cooling,"左侧散热鳍片"),
    "TB0T":(.battery,"电池最高温度"), "TB1T":(.battery,"电池传感器 1"),
    "TB2T":(.battery,"电池传感器 2"), "TBXT":(.battery,"电池温度（TB0T 同源）"),
    "TH0A":(.storage,"SSD 测点 1"), "TH0B":(.storage,"SSD 测点 2"),
    "TH0C":(.storage,"SSD 测点 3"), "TH0a":(.storage,"SSD 原始测点 1"),
    "TH0b":(.storage,"SSD 原始测点 2"), "TH0c":(.storage,"SSD 原始测点 3"),
    "TM0P":(.board,"内存邻近"), "TPCD":(.board,"平台控制器芯片（PCH）"),
    "TTLD":(.board,"左侧雷雳接口邻近"), "TTRD":(.board,"右侧雷雳接口邻近"),
    "TW0P":(.board,"无线网卡邻近"),
    "Ts0P":(.enclosure,"掌托 1"), "Ts1P":(.enclosure,"掌托 2"),
    "Ts0S":(.enclosure,"机身表面 0（估算）"), "Ts1S":(.enclosure,"机身表面 1（估算）"),
    "Ts2S":(.enclosure,"机身测点 2（位置待确认）"),
    "TCTD":(.diagnostic,"CPU 温度趋势"), "TCMc":(.diagnostic,"CPU eDRAM 热指示"),
    "TH0F":(.diagnostic,"SSD 相对温度（滤波）"), "TH0R":(.diagnostic,"SSD 相对温度"),
    "TH0x":(.diagnostic,"SSD 最大值")
]

func sensorGroup(_ token: String) -> SensorGroup {
    sensorCatalog[token]?.group ?? .other
}

struct Point: Codable, Identifiable {
    var id = UUID()
    var temperature: Int
    var percent: Int
}

struct Curve: Codable, Identifiable {
    var id = UUID().uuidString
    var name = ""
    var source = "TC0F"
    var points = [Point(temperature:45,percent:0), Point(temperature:65,percent:35),
                  Point(temperature:80,percent:75), Point(temperature:90,percent:100)]

    func value(_ t: Double) -> Double {
        guard let upper = points.firstIndex(where: { Double($0.temperature) >= t })
        else { return Double(points.last!.percent) }
        if upper == 0 { return Double(points[0].percent) }
        let a = points[upper-1], b = points[upper]
        return Double(a.percent) + Double(b.percent-a.percent) *
            (t-Double(a.temperature))/Double(b.temperature-a.temperature)
    }
}

struct Variable: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var percent = false
    var inputs = Set<String>()
    var token: String { id.uuidString }
}

struct Preset: Identifiable, Codable {
    var id = UUID().uuidString
    var name: String
    var outputs: [String]
    var seconds: Int
}

struct Settings: Codable {
    var curves = [Curve]()
    var variables = [Variable]()
    var outputs: [String]
    var presets = [Preset]()
    var windowSeconds = 5
    var selectedID = ""

    init() {
        func curve(_ name: String, _ source: String, _ nodes: [(Int,Int)]) -> Curve {
            Curve(name:name,source:source,points:nodes.map { Point(temperature:$0.0,percent:$0.1) })
        }
        let cpuQuiet = curve("CPU 静音","TC0F",[(55,0),(65,10),(75,30),(82,55),(87,80),(90,100)])
        let gpuQuiet = curve("GPU 静音","TG0D",[(50,0),(60,10),(70,30),(78,55),(85,80),(90,100)])
        let cpuCool = curve("CPU 降温","TC0F",[(40,0),(50,20),(60,40),(70,65),(80,90),(85,100)])
        let gpuCool = curve("GPU 降温","TG0D",[(40,0),(50,25),(60,50),(70,75),(80,100)])
        curves = [cpuQuiet,cpuCool,gpuQuiet,gpuCool]
        let quiet = Variable(name:"静音",percent:true,inputs:[cpuQuiet.id,gpuQuiet.id])
        let cool = Variable(name:"降温",percent:true,inputs:[cpuCool.id,gpuCool.id])
        variables = [quiet,cool]
        presets = [quiet,cool].map { Preset(name:$0.name,outputs:[$0.token,$0.token],seconds:5) }
        outputs = presets[1].outputs
        selectedID = presets[1].id
    }

    static func load(_ data: Data, legacyWindow: Int = 5) -> Settings {
        let decoder = JSONDecoder()
        if let saved = try? decoder.decode(Settings.self,from:data) { return saved }
        struct Legacy: Decodable {
            struct OldCurve: Decodable {
                let id: String?
                let name: String?
                let source: String
                let points: [Point]
            }
            let curves: [OldCurve]
            let variables: [Variable]
            let outputs: [String]
        }
        var settings = Settings()
        guard let old = try? decoder.decode(Legacy.self,from:data),
              old.curves.count >= 2, old.outputs.count == 2 else { return settings }
        let names = ["左曲线","右曲线"]
        settings.presets = []
        settings.selectedID = ""
        settings.curves = old.curves.enumerated().map { i, curve in
            let token = curve.id ?? names[i]
            return Curve(id:token,name:curve.name ?? token,source:curve.source,points:curve.points)
        }
        settings.variables = old.variables
        settings.outputs = old.outputs.enumerated().map { i, token in
            token.isEmpty ? settings.curves[i].id : token
        }
        settings.windowSeconds = legacyWindow
        for name in ["静音","降温"] {
            guard let mix = old.variables.first(where:{$0.percent && $0.name == name}) else { continue }
            let preset = Preset(name:name,outputs:[mix.token,mix.token],seconds:legacyWindow)
            settings.presets.append(preset)
            if preset.outputs == settings.outputs { settings.selectedID = preset.id }
        }
        return settings
    }

    var activePreset: Preset? {
        presets.first { $0.id == selectedID && $0.outputs == outputs && $0.seconds == windowSeconds }
    }

    mutating func select(_ preset: Preset) {
        selectedID = preset.id
        outputs = preset.outputs
        windowSeconds = preset.seconds
    }

    mutating func save(_ preset: Preset) {
        if let index = presets.firstIndex(where:{$0.id == preset.id}) {
            presets[index] = preset
        } else {
            presets.append(preset)
        }
        select(preset)
    }

    func referenced(_ token: String) -> Bool {
        outputs.contains(token) || presets.contains{$0.outputs.contains(token)} ||
            curves.contains{$0.source == token} ||
            variables.contains{$0.inputs.contains(token)}
    }

    func controlSensors() -> Set<String> {
        var required = Set(outputs)
        for mix in variables.reversed() where mix.percent && required.remove(mix.token) != nil {
            required.formUnion(mix.inputs)
        }
        for curve in curves where required.remove(curve.id) != nil {
            required.insert(curve.source)
        }
        for sensor in variables.reversed() where !sensor.percent && required.remove(sensor.token) != nil {
            required.formUnion(sensor.inputs)
        }
        return required.union(["TC0F","TG0D"])
    }

    func evaluate(_ temperatures: [String:Double]) -> [String:Double] {
        var results = temperatures
        func combine(_ variable: Variable) {
            let inputs = variable.inputs.compactMap { results[$0] }
            if inputs.count == variable.inputs.count { results[variable.token] = inputs.max() }
        }
        for variable in variables where !variable.percent { combine(variable) }
        for curve in curves {
            if let temperature = results[curve.source] {
                results[curve.id] = curve.value(temperature)
            }
        }
        for variable in variables where variable.percent { combine(variable) }
        return results
    }
}

struct Fan {
    var minimum: Int32 = 0
    var maximum: Int32 = 0
    var actual: Int32 = 0
    var target: Int32 = 0
    var manual = false
    var valid: Bool { minimum > 0 && maximum > minimum && actual >= 0 }
    func rpm(_ percent: Double) -> Int32 {
        minimum + Int32((Double(maximum-minimum)*percent/100).rounded())
    }
}

let sides = ["左风扇","右风扇"]

struct OutputWindow {
    private var samples: [(time: TimeInterval, values: [Double])] = []

    mutating func reset() {
        samples.removeAll()
    }

    mutating func apply(_ values: [Double], seconds: Int, now: TimeInterval,
                        hot: Bool) -> [Double] {
        if hot || seconds == 0 {
            reset()
            return hot ? [100,100] : values
        }
        samples.removeAll { now - $0.time >= Double(seconds) }
        samples.append((now,values))
        return values.indices.map { index in
            samples.reduce(0.0) { $0 + $1.values[index] } / Double(samples.count)
        }
    }
}

final class Model: ObservableObject {
    @Published var settings: Settings {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey:"settings")
            updateControlSensors()
            evaluate()
        }
    }
    private(set) var fans = [Fan(),Fan()]
    private(set) var values = [String:Double]()
    @Published private(set) var enabled = false
    @Published private(set) var busy = false
    private var window = OutputWindow()
    @Published var message = ""
    @Published var sensors = [String]()
    private(set) var diagnosticValues = [String:Double]()
    private var controlSensors = [String]()
    private var panelVisible = false
    private var showAllSensors = false
    private var temperatures = [String:Double]()
    private var connection: Int32 = -1
    @Published private(set) var loginEnabled = LoginAgent.enabled
    @Published private(set) var serviceInstalled = FanService.installed
    private var timer: Timer?
    private var sleeping = false
    @Published private(set) var resuming = false
    private var resumeDeadline: TimeInterval = 0
    var statusChanged: (() -> Void)?
    var ready: Bool { fans.allSatisfy(\.valid) && values["TC0F"] != nil }
    var hot: Bool { max(values["TC0F"] ?? 0,values["TG0D"] ?? 0) >= 90 }
    var controlling: Bool { connection >= 0 }
    var canEnable: Bool { ready && output(0) != nil && output(1) != nil }

    init() {
        let legacyWindow = UserDefaults.standard.object(forKey:"windowSeconds") as? Int ?? 5
        let data = UserDefaults.standard.data(forKey:"settings") ?? Data()
        settings = Settings.load(data,legacyWindow:legacyWindow)
        UserDefaults.standard.set(try? JSONEncoder().encode(settings),forKey:"settings")
        if !UserDefaults.standard.bool(forKey:"loginAgentConfigured") && UserDefaults.standard.bool(forKey:"loginConfigured") {
            let service = SMAppService.mainApp
            if service.status == .enabled || service.status == .requiresApproval {
                try? service.unregister()
            }
            setLoginEnabled(true)
        } else if loginEnabled {
            setLoginEnabled(true)
        }
        guard smcOpen() == 0, readSMC("FNum","ui8 ") == 2 else {
            message = "无法读取 AppleSMC，请从 Finder 启动应用"
            return
        }
        let count = readSMC("#KEY","ui32")
        for index in 0..<max(0,min(count,4096)) {
            let code = smcIndex(index)
            guard code >> 24 == 84 else { continue }
            let name = String(decoding:withUnsafeBytes(of:code.bigEndian){Array($0)},as:UTF8.self)
            if readSMC(name,"sp78") != .min { sensors.append(name) }
        }
        sensors.sort()
        updateControlSensors()
        refresh()
        scheduleRefresh()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main) { [weak self] _ in
            self?.prepareForSleep()
        }
        center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) { [weak self] _ in
            self?.wakeUp()
        }
    }

    private func prepareForSleep() {
        guard !sleeping else { return }
        sleeping = true
        resuming = enabled || resuming
        timer?.invalidate()
        if controlling { sendTargets(release:true) }
    }

    private func wakeUp() {
        guard sleeping else { return }
        sleeping = false
        // Refresh both hardware limits and readings before reconnecting.
        fans = [Fan(),Fan()]
        if resuming {
            resumeDeadline = ProcessInfo.processInfo.systemUptime + 10
            message = "正在恢复双风扇控制…"
        }
        refresh()
        scheduleRefresh()
    }

    private func resumeControl(mode: Int32) {
        if mode >= 0 && mode & 3 != 0 {
            resuming = false
            message = "风扇已处于手动模式，请检查其他控制软件"
        } else if mode >= 0 && canEnable && serviceInstalled {
            startControl()
            if enabled {
                resuming = false
                message = ""
            }
        }
        if resuming && ProcessInfo.processInfo.systemUptime >= resumeDeadline {
            resuming = false
            message = "唤醒后未能恢复控制，请检查读数和后台服务"
        }
        if !resuming { scheduleRefresh() }
    }

    func name(_ token: String) -> String {
        if let curve = settings.curves.first(where:{$0.id == token}) { return curve.name }
        if let variable = settings.variables.first(where:{$0.token == token}) { return variable.name }
        if let label = sensorCatalog[token]?.name { return label + " · " + token }
        return token
    }

    func customSources(_ percent: Bool) -> [String] {
        settings.variables.filter{$0.percent == percent}.map(\.token)
    }

    func options(_ percent: Bool) -> [String] {
        let sources = percent ? settings.curves.map(\.id) : sensors.filter { sensorGroup($0) != .diagnostic }
        return sources + customSources(percent)
    }

    func output(_ index: Int) -> Double? {
        values[settings.outputs[index]]
    }

    private func evaluate() {
        values = settings.evaluate(temperatures)
    }

    private func updateControlSensors() {
        let required = settings.controlSensors()
        controlSensors = sensors.filter { required.contains($0) }
    }

    func setPanelVisible(_ visible: Bool) {
        guard panelVisible != visible else { return }
        panelVisible = visible
        if visible { refresh() }
        scheduleRefresh()
    }

    func setFullSampling(_ full: Bool) {
        guard showAllSensors != full else { return }
        showAllSensors = full
        if panelVisible { refresh() }
    }

    private func scheduleRefresh() {
        timer?.invalidate()
        guard !sleeping, !sensors.isEmpty else { return }
        let interval: TimeInterval = panelVisible || controlling || resuming ? 1 : 5
        let next = Timer(timeInterval:interval,repeats:true) { [weak self] _ in self?.refresh() }
        next.tolerance = interval == 1 ? 0.05 : 0.5
        RunLoop.main.add(next,forMode:.common)
        timer = next
    }

    private func refresh() {
        guard !sleeping else { return }
        if panelVisible { objectWillChange.send() }
        let mode = readSMC("FS! ","ui16")
        for i in 0..<2 {
            func speed(_ suffix: String) -> Int32 { readSMC("F\(i)"+suffix,"fpe2") }
            if panelVisible || !fans[i].valid {
                fans[i].minimum = speed("Mn")
                fans[i].maximum = speed("Mx")
                fans[i].target = speed("Tg")
            }
            fans[i].actual = speed("Ac")
            fans[i].manual = mode >= 0 && mode & (1 << i) != 0
        }
        var temperatures = [String:Double]()
        var diagnostics = [String:Double]()
        for sensor in panelVisible && showAllSensors ? sensors : controlSensors {
            let value = Double(readSMC(sensor,"sp78"))/256
            if sensorGroup(sensor) == .diagnostic {
                if value > -127 && value <= 125 { diagnostics[sensor] = value }
            } else if value > 0 && value <= 125 {
                temperatures[sensor] = value
            }
        }
        diagnosticValues = diagnostics
        self.temperatures = temperatures
        evaluate()
        if controlling {
            if mode < 0 || !ready { disconnect("读取失败，已释放控制") }
            else { sendTargets() }
        } else if resuming {
            resumeControl(mode:mode)
        }
        statusChanged?()
    }

    func setEnabled(_ requested: Bool) {
        if resuming && !requested {
            resuming = false
            message = ""
            scheduleRefresh()
            return
        }
        guard !busy, requested != enabled else { return }
        if !requested {
            sendTargets(release:true)
            return
        }
        guard canEnable else { message = "请检查两侧的转速来源和传感器读数"; return }
        if fans.contains(where: { $0.manual }) {
            let alert = NSAlert()
            alert.messageText = "已有风扇处于手动模式"
            alert.informativeText = "请先停止其他风扇控制软件。接管后，关闭开关会将两个风扇恢复为系统自动。"
            alert.addButton(withTitle:"接管")
            alert.addButton(withTitle:"取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        message = ""
        if serviceInstalled {
            startControl()
        } else {
            changeService(install:true)
        }
    }

    func setLoginEnabled(_ requested: Bool) {
        do {
            try LoginAgent.setEnabled(requested)
            UserDefaults.standard.set(true,forKey:"loginAgentConfigured")
            loginEnabled = LoginAgent.enabled
        } catch {
            message = "登录项设置失败：\(error.localizedDescription)"
        }
    }

    func changeService(install: Bool) {
        guard !busy, !enabled else { return }
        busy = true
        FanService.changeInstallation(install:install) { [weak self] ok in
            guard let self else { return }
            self.busy = false
            self.serviceInstalled = FanService.installed
            guard ok else { self.message = "控制服务设置未完成，请检查管理员授权"; return }
            self.message = ""
            if install && !self.sleeping { self.startControl() }
        }
    }

    private func startControl() {
        do {
            connection = try FanService.connect()
            scheduleRefresh()
            sendTargets()
        } catch {
            disconnect("控制服务连接失败，请移除服务后重新启用")
        }
    }

    private func sendTargets(release: Bool = false) {
        guard controlling else { return }
        var targets = [Int32](repeating:0,count:2)
        if !release {
            guard ready, let left = output(0), let right = output(1) else {
                disconnect("转速来源不可用，已释放控制")
                return
            }
            let smooth = window.apply([left,right],seconds:settings.windowSeconds,
                                      now:ProcessInfo.processInfo.systemUptime,hot:hot)
            targets = [fans[0].rpm(smooth[0]), fans[1].rpm(smooth[1])]
        }
        var noSignal: Int32 = 1
        setsockopt(connection,SOL_SOCKET,SO_NOSIGPIPE,&noSignal,4)
        var timeout = timeval(tv_sec:2,tv_usec:0)
        setsockopt(connection,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))
        let sent = targets.withUnsafeBytes { send(connection,$0.baseAddress,8,0) }
        let received = targets.withUnsafeMutableBytes { recv(connection,$0.baseAddress,8,MSG_WAITALL) }
        guard sent == 8, received == 8 else { disconnect("控制中断，请检查风扇模式"); return }
        if release {
            disconnect("")
        } else {
            for i in 0..<2 { fans[i].target = targets[i] }
            if !enabled { enabled = true }
        }
    }

    func disconnect(_ reason: String) {
        window.reset()
        enabled = false
        if controlling {
            close(connection)
            connection = -1
            scheduleRefresh()
        }
        message = reason
    }
}
