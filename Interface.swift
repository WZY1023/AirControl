import SwiftUI

private let accent = Color(red:0.04,green:0.58,blue:0.55)

struct Panel: View {
    @ObservedObject var model: Model
    @State private var tab = 4
    @State private var draft: Preset?
    private var needsAllSensors: Bool { tab != 4 || draft != nil }

    var body: some View {
        VStack(spacing:14) {
            HStack {
                Image(systemName:"fanblades.fill").foregroundColor(accent)
                Text("风控").font(.title3.bold())
                Button { NSApp.terminate(nil) } label: { Image(systemName:"power") }
                    .buttonStyle(.plain).help("退出并释放控制")
                Spacer()
                if model.hot {
                    Text("高温保护").foregroundColor(.orange)
                }
                Grid(alignment:.trailing,horizontalSpacing:8,verticalSpacing:2) {
                    GridRow {
                        Text("CPU").foregroundColor(.secondary)
                        Text(temperature(model.values["TC0F"]))
                    }
                    GridRow {
                        Text("GPU").foregroundColor(.secondary)
                        Text(temperature(model.values["TG0D"]))
                    }
                }.monospacedDigit()
            }
            if !model.message.isEmpty {
                Text(model.message).foregroundColor(.orange).font(.caption)
            }
            Picker("",selection:$tab) {
                Text("物理传感器").tag(0)
                Text("自定义传感器").tag(1)
                Text("自定义曲线").tag(2)
                Text("混合控制").tag(3)
                Text("风扇控制").tag(4)
            }.pickerStyle(.segmented).labelsHidden()
            switch tab {
            case 0:
                SensorList(model:model)
            case 1,3:
                Variables(model:model,isMix:tab == 3).id(tab)
            case 2:
                Curves(model:model)
            default:
                if let draft {
                    PresetEditor(model:model,preset:draft) { self.draft = nil }
                } else {
                    fanControls
                }
            }
        }
        .padding(18).frame(width:486,height:572,alignment:.top)
        .tint(accent)
        .onAppear { model.setFullSampling(needsAllSensors) }
        .onChange(of:needsAllSensors) { model.setFullSampling($0) }
    }

    @ViewBuilder private var fanControls: some View {
        HStack {
            Picker("预设",selection:Binding(get:{ model.settings.activePreset?.id ?? "" },set:{ id in
                if let preset = model.settings.presets.first(where:{$0.id == id}) {
                    model.settings.select(preset)
                }
            })) {
                ForEach(model.settings.presets) { preset in Text(preset.name).tag(preset.id) }
                if model.settings.activePreset == nil { Text("自定义").tag("") }
            }
            Button("新增") {
                draft = Preset(name:"",outputs:model.settings.outputs,seconds:model.settings.windowSeconds)
            }
            Button("编辑") { draft = model.settings.activePreset }
                .disabled(model.settings.activePreset == nil)
        }.disabled(model.busy)
        HStack {
            Text("双风扇控制").font(.headline)
            Spacer()
            if model.busy || model.resuming { ProgressView().controlSize(.small) }
            Toggle("双风扇控制",isOn:Binding(get:{ model.enabled || model.resuming },set:model.setEnabled))
                .labelsHidden().toggleStyle(.switch)
                .disabled(model.busy || (!model.enabled && !model.resuming && !model.canEnable))
        }
        if !model.canEnable && !model.enabled && !model.resuming {
            Text("请为两侧选择有有效读数的转速来源").font(.caption).foregroundColor(.orange)
        }
        ForEach(0..<2,id:\.self) { index in
            FanCard(model:model,index:index)
        }
        WindowPicker(seconds:$model.settings.windowSeconds)
        Text("按窗口内的平均百分比调速。CPU 或独显达到 90 °C 时立即全速。")
            .font(.caption).foregroundColor(.secondary)
        Divider()
        HStack {
            Toggle("登录时启动",isOn:Binding(get:{model.loginEnabled},set:model.setLoginEnabled))
            Spacer()
            if model.serviceInstalled {
                Button("移除控制服务") { model.changeService(install:false) }
                    .disabled(model.enabled || model.busy || model.resuming)
            } else {
                Text("首次启用需授权安装控制服务").font(.caption).foregroundColor(.secondary)
            }
        }
    }
}

struct WindowPicker: View {
    @Binding var seconds: Int
    var body: some View {
        Picker("窗口平滑",selection:$seconds) {
            Text("关闭").tag(0)
            ForEach([3,5,10,15,30],id:\.self) { seconds in
                Text("\(seconds) 秒").tag(seconds)
            }
        }.pickerStyle(.segmented)
    }
}

struct SourcePicker: View {
    @ObservedObject var model: Model
    let label: String
    @Binding var source: String
    var body: some View {
        Picker(label,selection:$source) {
            Section("自定义曲线") {
                ForEach(model.settings.curves) { curve in Text(curve.name).tag(curve.id) }
            }
            if !model.customSources(true).isEmpty {
                Section("混合控制") {
                    ForEach(model.customSources(true),id:\.self) { token in
                        Text(model.name(token)).tag(token)
                    }
                }
            }
        }
    }
}

struct PresetEditor: View {
    @ObservedObject var model: Model
    @State var preset: Preset
    let dismiss: () -> Void
    @State private var confirmDelete = false
    private var name: String { preset.name.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var duplicate: Bool {
        model.settings.presets.contains { $0.id != preset.id && $0.name == name }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("预设设置").font(.headline)
            TextField("预设名称",text:$preset.name)
            ForEach(0..<2,id:\.self) { index in
                HStack {
                    SourcePicker(model:model,label:sides[index],source:$preset.outputs[index])
                    Text(percent(model.values[preset.outputs[index]])).monospacedDigit()
                }
            }
            WindowPicker(seconds:$preset.seconds)
            if duplicate || name == "自定义" {
                Text("请使用其他预设名称").foregroundColor(.orange)
            }
            Spacer()
            HStack {
                if model.settings.presets.contains(where:{$0.id == preset.id}) {
                    Button("删除预设") { confirmDelete = true }
                        .alert("删除此预设？",isPresented:$confirmDelete) {
                            Button("取消",role:.cancel) {}
                            Button("删除",role:.destructive) {
                                model.settings.presets.removeAll{$0.id == preset.id}
                                dismiss()
                            }
                        }
                }
                Spacer()
                Button("取消") { dismiss() }
                Button("保存并应用") {
                    preset.name = name
                    model.settings.save(preset)
                    dismiss()
                }.disabled(name.isEmpty || duplicate || name == "自定义")
            }
        }
    }
}

private func temperature(_ value: Double?) -> String {
    value.map { String(format:"%.1f °C",$0) } ?? "—"
}

private func percent(_ value: Double?) -> String {
    value.map { String(format:"%.0f%%",$0) } ?? "—"
}

struct FanCard: View {
    @ObservedObject var model: Model
    let index: Int
    var body: some View {
        let fan = model.fans[index]
        let active = model.enabled
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(sides[index]).fontWeight(.medium)
                Text(active ? "控制中" : fan.manual ? "手动" : "自动")
                    .font(.caption).foregroundColor(active ? accent : .secondary)
                Spacer()
                Text(fan.valid ? String(fan.actual/4) : "—").font(.system(size:22,weight:.medium,design:.rounded))
                Text("RPM").font(.caption).foregroundColor(.secondary)
            }.monospacedDigit()
            HStack {
                SourcePicker(model:model,label:"转速来源",source:$model.settings.outputs[index])
                    .disabled(model.busy)
                Text(percent(model.output(index))).monospacedDigit().foregroundColor(accent)
            }
            HStack {
                Text(fan.valid ? "\(fan.minimum/4) – \(fan.maximum/4) RPM" : "—")
                    .foregroundColor(.secondary)
                Spacer()
                if let value = model.output(index), fan.valid {
                    let speed = (active ? fan.target : fan.rpm(model.hot ? 100 : value))/4
                    Text("\(active ? "目标" : "预计") \(speed) RPM").monospacedDigit()
                }
            }.font(.caption)
        }
        .padding(12).background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:12))
    }
}

struct Curves: View {
    @ObservedObject var model: Model
    @State private var draft: Curve?

    var body: some View {
        if let curve = draft {
            CurveEditor(model:model,curve:curve) { draft = nil }
        } else {
            HStack {
                Text("温度 → 转速百分比").foregroundColor(.secondary)
                Spacer()
                Button("新增曲线") { draft = Curve() }
            }
            ScrollView {
                ForEach(model.settings.curves) { curve in
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(curve.name).fontWeight(.medium)
                            Text(model.name(curve.source) + "  " + temperature(model.values[curve.source]))
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(percent(model.values[curve.id])).monospacedDigit().foregroundColor(accent)
                        Button("编辑") { draft = curve }
                        Button { model.settings.curves.removeAll{$0.id == curve.id} } label: {
                            Image(systemName:"trash")
                        }.disabled(model.settings.referenced(curve.id)).help("先移除对该曲线的引用")
                    }.padding(.vertical,8)
                    Divider()
                }
            }
        }
    }
}

struct CurveEditor: View {
    @ObservedObject var model: Model
    @State var curve: Curve
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing:10) {
            TextField("曲线名称",text:$curve.name)
            HStack {
                Picker("温度来源",selection:$curve.source) {
                    if !model.customSources(false).isEmpty {
                        Section("自定义传感器") {
                            ForEach(model.customSources(false),id:\.self) { token in
                                Text(model.name(token)).tag(token)
                            }
                        }
                    }
                    ForEach(SensorGroup.allCases.filter{$0 != .diagnostic}) { group in
                        let tokens = model.sensors.filter{sensorGroup($0) == group}
                        if !tokens.isEmpty {
                            Section(group.rawValue) {
                                ForEach(tokens,id:\.self) { token in
                                    Text(model.name(token)).tag(token)
                                        .disabled(model.values[token] == nil)
                                }
                            }
                        }
                    }
                    if sensorGroup(curve.source) == .diagnostic {
                        Text(model.name(curve.source)).tag(curve.source).disabled(true)
                    }
                }
                Text(temperature(model.values[curve.source])).monospacedDigit()
            }
            Chart(curve:curve,temperature:model.values[curve.source]).frame(height:112)
            HStack {
                Text("温度 °C").frame(width:100)
                Text("转速 %").frame(width:100)
                Spacer()
                Button("添加节点",action:add).disabled(gap == nil)
            }.font(.caption)
            ScrollView {
                VStack(spacing:6) {
                    ForEach(Array(curve.points.enumerated()),id:\.element.id) { i, point in
                        let lower = i == 0 ? 0 : curve.points[i-1].temperature+1
                        let upper = i == curve.points.count-1 ? 110 : curve.points[i+1].temperature-1
                        HStack {
                            NumberEdit(value:$curve.points[i].temperature,range:lower...upper)
                            NumberEdit(value:$curve.points[i].percent,range:0...100)
                            Spacer()
                            Button { curve.points.remove(at:i) } label: { Image(systemName:"minus.circle") }
                                .buttonStyle(.plain).disabled(curve.points.count <= 2)
                        }
                    }
                }.padding(.trailing,8)
            }
            HStack {
                let value = model.values[curve.source].map { curve.value($0) }
                Text("输出 " + percent(value)).foregroundColor(accent).monospacedDigit()
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    if let index = model.settings.curves.firstIndex(where:{$0.id == curve.id}) {
                        model.settings.curves[index] = curve
                    } else { model.settings.curves.append(curve) }
                    dismiss()
                }
                .disabled(curve.name.trimmingCharacters(in:.whitespaces).isEmpty)
            }
        }
    }

    var gap: Int? {
        let points = curve.points
        return (1..<points.count).filter{points[$0].temperature - points[$0-1].temperature > 1}
            .max{ points[$0].temperature-points[$0-1].temperature < points[$1].temperature-points[$1-1].temperature }
    }

    func add() {
        guard let i = gap else { return }
        let t = (curve.points[i-1].temperature+curve.points[i].temperature)/2
        curve.points.insert(Point(temperature:t,percent:Int(curve.value(Double(t)).rounded())),at:i)
    }
}

struct NumberEdit: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    @State private var text = ""
    @FocusState private var editing: Bool
    var body: some View {
        HStack(spacing:4) {
            TextField("",text:$text).focused($editing).onSubmit(commit)
                .onChange(of:editing) { focus in if !focus { commit() } }
                .onChange(of:value) { new in text = String(new) }
                .onAppear { text = String(value) }
            Stepper("",value:$value,in:range).labelsHidden()
        }.frame(width:100)
    }
    func commit() {
        value = min(range.upperBound,max(range.lowerBound,Int(text) ?? value))
        text = String(value)
    }
}

struct Chart: View {
    let curve: Curve
    let temperature: Double?
    var body: some View {
        Canvas { context, size in
            let left = 32.0, top = 9.0, width = size.width-44, height = size.height-29
            func position(_ t: Double,_ p: Double) -> CGPoint {
                CGPoint(x:left+width*t/110,y:top+height*(1-p/100))
            }
            for p in [0,50,100] {
                let origin = position(0,Double(p))
                var grid = Path()
                grid.move(to:origin)
                grid.addLine(to:position(110,Double(p)))
                context.stroke(grid,with:.color(.secondary.opacity(0.25)))
                context.draw(Text("\(p)%").font(.caption2).foregroundColor(.secondary),
                             at:CGPoint(x:0,y:origin.y),anchor:.leading)
            }
            for t in [0,30,60,90,110] {
                context.draw(Text("\(t)°").font(.caption2).foregroundColor(.secondary),
                             at:CGPoint(x:position(Double(t),0).x,y:size.height-7))
            }
            var line = Path()
            line.move(to:position(0,curve.value(0)))
            for point in curve.points {
                line.addLine(to:position(Double(point.temperature),Double(point.percent)))
            }
            line.addLine(to:position(110,curve.value(110)))
            context.stroke(line,with:.color(accent),lineWidth:2)
            for point in curve.points {
                let center = position(Double(point.temperature),Double(point.percent))
                context.fill(Circle().path(in:CGRect(x:center.x-3,y:center.y-3,width:6,height:6)),with:.color(accent))
            }
            if let t = temperature {
                let center = position(min(110,t),curve.value(t))
                context.fill(Circle().path(in:CGRect(x:center.x-5,y:center.y-5,width:10,height:10)),with:.color(.orange))
            }
        }
    }
}

struct SensorList: View {
    @ObservedObject var model: Model
    @State private var search = ""
    @State private var filter: SensorGroup?

    var body: some View {
        let query = search.trimmingCharacters(in:.whitespacesAndNewlines)
        let matches = model.sensors.filter { token in
            let group = sensorGroup(token)
            return (filter == nil || filter == group) &&
                (query.isEmpty || model.name(token).localizedCaseInsensitiveContains(query) ||
                    group.rawValue.localizedCaseInsensitiveContains(query))
        }
        HStack {
            TextField("搜索名称、分组或 SMC 键",text:$search)
            Picker("分组",selection:$filter) {
                Text("全部").tag(SensorGroup?.none)
                ForEach(SensorGroup.allCases.filter{group in model.sensors.contains{sensorGroup($0) == group}}) { group in
                    Text(group.rawValue).tag(Optional(group))
                }
            }.labelsHidden().frame(width:130)
        }
        if matches.isEmpty {
            Text("没有匹配的传感器").foregroundColor(.secondary)
        }
        ScrollView {
            LazyVStack(spacing:0) {
                ForEach(SensorGroup.allCases) { group in
                    let tokens = matches.filter{sensorGroup($0) == group}
                    if !tokens.isEmpty {
                        HStack {
                            Text(group.rawValue).font(.headline)
                            if group == .diagnostic {
                                Text("仅供查看").font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                        }.padding(.vertical,8)
                        ForEach(tokens,id:\.self) { token in
                            HStack {
                                Text(sensorCatalog[token]?.name ?? "未识别测点")
                                Text(token).font(.system(.caption,design:.monospaced)).foregroundColor(.secondary)
                                Spacer()
                                Text(reading(token)).monospacedDigit()
                                    .foregroundColor(model.values[token] == nil ? .secondary : .primary)
                            }.padding(.vertical,6)
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func reading(_ token: String) -> String {
        if sensorGroup(token) == .diagnostic {
            return model.diagnosticValues[token].map { String(format:"%+.2f °C",$0) } ?? "不可用"
        }
        return temperature(model.values[token])
    }
}

struct Variables: View {
    @ObservedObject var model: Model
    let isMix: Bool
    @State private var draft: Variable?

    var body: some View {
        if let variable = draft {
            VariableEditor(model:model,variable:variable) { draft = nil }
        } else {
            ScrollView {
                group()
            }
        }
    }

    private func group() -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Image(systemName:isMix ? "fanblades" : "thermometer")
                    .foregroundColor(accent)
                Text(isMix ? "混合控制" : "自定义传感器").font(.headline)
                Spacer()
                Button {
                    draft = Variable(name:isMix ? "最高转速" : "最高温度",percent:isMix)
                } label: {
                    Label("新增",systemImage:"plus")
                }
            }
            Text(isMix ? "多个转速百分比 → 最高百分比 · 用于风扇输出" :
                         "多个温度 → 最高温度 · 用于曲线温度来源")
                .font(.caption).foregroundColor(.secondary)
            ForEach(model.settings.variables.filter{$0.percent == isMix}) { variable in
                Divider()
                HStack {
                    VStack(alignment:.leading) {
                        Text(variable.name).fontWeight(.medium)
                        Text(variable.inputs.map(model.name).sorted().joined(separator:"、"))
                            .font(.caption).foregroundColor(.secondary).lineLimit(2)
                    }
                    Spacer()
                    let value = model.values[variable.token]
                    Text(isMix ? percent(value) : temperature(value))
                        .monospacedDigit().foregroundColor(accent)
                    Button("编辑") { draft = variable }
                    Button { model.settings.variables.removeAll{$0.id == variable.id} } label: {
                        Image(systemName:"trash")
                    }.disabled(model.settings.referenced(variable.token)).help("先移除对该变量的引用")
                }.padding(.vertical,4)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:12))
    }

}

struct VariableEditor: View {
    @ObservedObject var model: Model
    @State var variable: Variable
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(variable.percent ? "混合控制" : "自定义传感器").font(.headline)
            TextField("名称",text:$variable.name)
            HStack {
                Text(variable.percent ? "选择转速百分比" : "选择温度来源")
                Spacer()
                let output = variable.inputs.compactMap { model.values[$0] }
                let maximum = output.count == variable.inputs.count ? output.max() : nil
                Text("最大值 " + (variable.percent ? percent(maximum) : temperature(maximum)))
                    .foregroundColor(accent).monospacedDigit()
            }.font(.caption)
            ScrollView {
                let sources = model.options(variable.percent).prefix(while:{$0 != variable.token})
                let legacy = variable.inputs.subtracting(sources)
                ForEach(Array(sources) + legacy.sorted(),id:\.self) { token in
                    HStack {
                        Toggle(model.name(token),isOn:Binding(get:{variable.inputs.contains(token)},set:{ selected in
                            if selected { variable.inputs.insert(token) } else { variable.inputs.remove(token) }
                        })).disabled(model.values[token] == nil && !variable.inputs.contains(token))
                        Spacer()
                        let value = model.values[token]
                        Text(variable.percent ? percent(value) : temperature(value))
                            .monospacedDigit().foregroundColor(.secondary)
                    }.padding(.vertical,3)
                }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    if let index = model.settings.variables.firstIndex(where:{$0.id == variable.id}) {
                        model.settings.variables[index] = variable
                    } else { model.settings.variables.append(variable) }
                    dismiss()
                }.disabled(variable.name.trimmingCharacters(in:.whitespaces).isEmpty || variable.inputs.isEmpty)
            }
        }
    }
}
