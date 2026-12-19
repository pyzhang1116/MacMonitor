import SwiftUI

// MARK: - 弹窗模式标记（弹窗里收起/展开不要动画，避免高度与 NSScrollView 不同步）

struct CompactKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var mmCompact: Bool { get { self[CompactKey.self] } set { self[CompactKey.self] = newValue } } }

// MARK: - 通用卡片

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    @State private var expanded: Bool
    @Environment(\.mmCompact) private var compact

    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
        let key = "card.expanded." + title
        _expanded = State(initialValue: UserDefaults.standard.object(forKey: key) as? Bool ?? true)
    }

    private var defaultKey: String { "card.expanded." + title }

    private func toggle() {
        let next = !expanded
        if compact {
            expanded = next          // 弹窗里直接切，动画会让内容高度与文档高度错位
        } else {
            withAnimation(.easeInOut(duration: 0.16)) { expanded = next }
        }
        UserDefaults.standard.set(next, forKey: defaultKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: expanded ? 10 : 0) {
            Button(action: toggle) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded ? "收起" : "展开")
            .onReceive(NotificationCenter.default.publisher(for: .mmSetAllCards)) { note in
                guard let want = note.object as? Bool else { return }
                if compact { expanded = want }
                else { withAnimation(.easeInOut(duration: 0.16)) { expanded = want } }
                UserDefaults.standard.set(want, forKey: defaultKey)
            }

            if expanded {
                content()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.07)))
    }
}

extension Notification.Name {
    static let mmSetAllCards = Notification.Name("mm.setAllCards")
}

struct Bar: View {
    var value: Double      // 0...1
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.09))
                Capsule().fill(color)
                    .frame(width: max(2, geo.size.width * CGFloat(min(max(value, 0), 1))))
            }
        }
        .frame(height: 6)
    }
}

/// 多段彩条（内存细分用）
struct SegmentedBar: View {
    struct Segment: Identifiable {
        let id: Int
        var value: Double
        var color: Color
    }
    var segments: [Segment]
    var total: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            HStack(spacing: 1) {
                ForEach(segments) { seg in
                    Rectangle()
                        .fill(seg.color)
                        .frame(width: max(0, w * CGFloat(min(seg.value / max(total, 1), 1))))
                }
            }
        }
        .frame(height: 9)
        .clipShape(Capsule())
        .background(Capsule().fill(Color.primary.opacity(0.09)))
    }
}

struct Sparkline: View {
    var values: [Double]
    var maxValue: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { p in
                guard values.count > 1 else { return }
                let stepX = w / CGFloat(values.count - 1)
                for (i, v) in values.enumerated() {
                    let x = CGFloat(i) * stepX
                    let y = h - h * CGFloat(min(max(v, 0), maxValue) / maxValue)
                    if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                    else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        }
    }
}

// MARK: - 主视图

struct DetailView: View {
    @ObservedObject var model: MonitorModel
    /// true = 塞进菜单栏弹窗（窄、固定高、透明底、底部带设置与操作）
    var compact: Bool = false
    var onCopy: () -> Void = {}
    var onOpenWindow: () -> Void = {}
    /// 弹窗模式：把当前内容高度报给 AppKit，用来同步 NSScrollView 的 documentView 高度
    var onHeight: (CGFloat) -> Void = { _ in }

    @State private var loginOn = LoginItem.isEnabled

    static let hhmm: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    // 优化卡状态
    @State private var freeing = false
    @State private var freeNote = ""
    @State private var showHeavy = false
    @State private var scanning = false
    @State private var scanned = false
    @State private var targets: [Optimizer.CleanTarget] = []
    @State private var diskNote = ""
    @State private var speedRunning = false
    @State private var speedResult: DiskSpeed.Result?

    private var s: MetricSample? { model.sample }
    private var coreCount: Int { ProcessInfo.processInfo.activeProcessorCount }

    var body: some View {
        if compact {
            stack
                .environment(\.mmCompact, true)
                .background(
                    GeometryReader { g in
                        Color.clear
                            .onAppear { onHeight(g.size.height) }
                            .onChange(of: g.size.height) { h in onHeight(h) }
                    }
                )
        } else {
            ScrollView { stack }
                .frame(minWidth: 480, idealWidth: 540, minHeight: 620, idealHeight: 980)
                .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var stack: some View {
        VStack(spacing: compact ? 10 : 14) {
            header
            displayCard
            cpuCard
            memoryCard
            tempCard
            powerCard
            optimizeCard
            processCard
            diskCard
            smartCard
            bluetoothCard
            chartCard
            settingsCard
            if compact { popoverFooter }
        }
        .padding(compact ? 12 : 18)
    }

    // MARK: 显示器（亮度 / 音量，DDC/CI）

    private var displayCard: some View {
        Card(title: "显示器 · \(DisplayPower.model)") {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.yellow)
                        .frame(width: 14)
                    Text("亮度")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, alignment: .leading)
                    Slider(value: Binding(get: { Double(model.displayBrightness ?? 70) },
                                          set: { model.setDisplayBrightness(Int($0.rounded())) }),
                           in: 0...100)
                        .controlSize(.mini)
                        .disabled(!DisplayVolume.available)
                    Text(model.displayBrightness.map { "\($0)%" } ?? "--")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
                HStack(spacing: 6) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.cyan)
                        .frame(width: 14)
                    Text("音量")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, alignment: .leading)
                    Slider(value: Binding(get: { Double(model.displayVolume ?? 50) },
                                          set: { model.setDisplayVolume(Int($0.rounded())) }),
                           in: 0...100)
                        .controlSize(.mini)
                        .disabled(!DisplayVolume.available)
                    Text(model.displayVolume.map { "\($0)%" } ?? "--")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
                Text(DisplayVolume.available
                     ? "DDC/CI · VCP 0x10 亮度 / 0x62 音量 · 显示器喇叭"
                     : "需要 m1ddc：brew install m1ddc")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 20)

                HStack(spacing: 6) {
                    Toggle("F10 / F11 / F12 调显示器音量", isOn: Binding(get: { model.mediaKeysOn },
                                                                  set: { model.mediaKeysOn = $0 }))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 10))
                    Spacer(minLength: 0)
                    if model.mediaKeysOn {
                        if model.axTrusted {
                            Text("已接管 · 静音/减/加 6%")
                                .font(.system(size: 9))
                                .foregroundStyle(.green)
                        } else {
                            HStack(spacing: 8) {
                                Text("未授权 · 系统还在用电脑音量")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.orange)
                                Button("去授权") {
                                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 9))
                                Button("重开 App") { model.relaunchApp() }
                                    .buttonStyle(.link)
                                    .font(.system(size: 9))
                            }
                        }
                    } else {
                        Text("默认由系统处理（对这台屏无效）")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.leading, 20)
            }
        }
    }

    // MARK: 设置（原右键菜单项，现在窗口与弹窗里都有）

    private var settingsCard: some View {
        Card(title: "设置") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    settingLabel("采样")
                    Picker("", selection: Binding(get: { model.interval },
                                                 set: { model.setInterval($0) })) {
                        ForEach([2.0, 3.0, 5.0, 10.0], id: \.self) { sec in
                            Text("\(Int(sec)) 秒").tag(sec)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 190)
                    Spacer(minLength: 0)
                    Toggle("开机启动", isOn: $loginOn)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 10))
                        .onChange(of: loginOn) { on in
                            if on { loginOn = LoginItem.enable() } else { LoginItem.disable() }
                        }
                }
                HStack(spacing: 6) {
                    settingLabel("显示器")
                    Toggle("计入", isOn: Binding(get: { model.monitorEnabled },
                                                set: { model.setMonitorEnabled($0) }))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 10))
                    Picker("", selection: Binding(get: { model.monitorWatts },
                                                 set: { model.setMonitorWatts($0) })) {
                        ForEach(DisplayPower.presets, id: \.self) { w in
                            Text("\(Int(w)) W").tag(w)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 190)
                    .disabled(!model.monitorEnabled)
                    Spacer(minLength: 0)
                }
                Text("\(DisplayPower.model) · 能源效率 " + String(format: "%.1f", DisplayPower.energyEfficiency) + " cd/W"
                     + (model.monitorEnabled ? "" : " · 当前未计入"))
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 40)

            }
        }
    }

    private func settingLabel(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .frame(width: 34, alignment: .leading)
    }

    private var popoverFooter: some View {
        HStack(spacing: 8) {
            Button("详细窗口") { NSApp.activate(ignoringOtherApps: true); onOpenWindow() }
            Button("复制快照") { onCopy() }
            Button("重新统计") { model.scanStorage(force: true) }
                .disabled(model.storageScanning)
            Spacer(minLength: 4)
            Button("退出") { NSApp.terminate(nil) }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.system(size: 11))
    }

    // MARK: 设备
    private var internalHealth: NVMeHealth? {
        model.disks.first(where: { $0.isInternal })?.health
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "desktopcomputer")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(DeviceInfo.computerName)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(DeviceInfo.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 2) {
                Button { postAll(false) } label: { Image(systemName: "rectangle.compress.vertical") }
                    .help("全部收起")
                Button { postAll(true) } label: { Image(systemName: "rectangle.expand.vertical") }
                    .help("全部展开")
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.trailing, 4)

            if let h = internalHealth {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("SSD 健康 \(h.lifeLeft)%")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(healthColor(h.usedPercent))
                    Text("累计写入 " + Format.bytes(UInt64(h.writtenBytes)))
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("SMART 读取中…")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func postAll(_ expanded: Bool) {
        NotificationCenter.default.post(name: .mmSetAllCards, object: expanded)
    }

    private func healthColor(_ usedPercent: Int) -> Color {
        switch usedPercent {
        case ..<60: return .green
        case ..<85: return .orange
        default: return .red
        }
    }

    private func installHelper() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = HelperInstaller.install()
            DispatchQueue.main.async { model.tick() }
        }
    }

    private func speedTest() {
        speedRunning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let r = DiskSpeed.run(sizeMB: 1024)
            DispatchQueue.main.async {
                speedRunning = false
                speedResult = r
            }
        }
    }

    // MARK: CPU
    private var cpuCard: some View {
        Card(title: "CPU") {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(s.map { String(format: "%.0f%%", $0.cpu) } ?? "--")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(loadColor(s?.cpu ?? 0))
                Text("\(coreCount) 核")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("温度 " + Format.temp(s?.cpuTemp ?? 0))
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(tempColor(s?.cpuTemp ?? 0))
            }
            Bar(value: (s?.cpu ?? 0) / 100, color: loadColor(s?.cpu ?? 0))
            if !model.coreLoads.isEmpty {
                HStack(spacing: 3) {
                    ForEach(Array(model.coreLoads.enumerated()), id: \.offset) { _, v in
                        GeometryReader { geo in
                            VStack {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(loadColor(v).opacity(0.35 + 0.65 * min(v / 100, 1)))
                                    .frame(height: max(2, geo.size.height * CGFloat(min(v / 100, 1))))
                            }
                        }
                        .frame(height: 22)
                    }
                }
            }
        }
    }

    // MARK: 内存（细分）
    private var memoryCard: some View {
        let m = model.memory
        let total = Double(max(m.total, 1))
        return Card(title: "内存") {
            HStack(alignment: .firstTextBaseline) {
                Text(String(format: "%@ / %@", Format.bytes(m.used), Format.bytes(m.total)))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Spacer()
                Text(String(format: "%.0f%%", m.usedPercent))
                    .font(.system(size: 18, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(usageColor(m.usedPercent))
            }

            SegmentedBar(segments: [
                .init(id: 0, value: Double(m.app), color: .blue),
                .init(id: 1, value: Double(m.wired), color: .purple),
                .init(id: 2, value: Double(m.compressed), color: .orange),
                .init(id: 3, value: Double(m.cached), color: .teal),
                .init(id: 4, value: Double(m.free), color: Color.gray.opacity(0.35))
            ], total: total)

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    legend(.blue, "应用", m.app)
                    legend(.purple, "联动", m.wired)
                }
                GridRow {
                    legend(.orange, "压缩", m.compressed)
                    legend(.teal, "缓存", m.cached)
                }
                GridRow {
                    legend(Color.gray.opacity(0.5), "空闲", m.free)
                    Color.clear.frame(height: 1)
                }
            }
        }
    }

    private func legend(_ color: Color, _ name: String, _ value: UInt64) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(name).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(Format.bytes(value))
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 温度
    private var externalTemp: Double {
        model.externalDisks.compactMap(\.temp).max() ?? 0
    }

    private var ssdTemp: Double {
        model.internalDisk?.temp ?? s?.ssdTemp ?? 0
    }

    private var tempCard: some View {
        Card(title: "温度") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                GridRow {
                    dotLabel("CPU", s?.cpuTemp ?? 0)
                    tempValue(s?.cpuTemp ?? 0)
                    dotLabel("GPU", s?.gpuTemp ?? 0)
                    tempValue(s?.gpuTemp ?? 0)
                }
                GridRow {
                    dotLabel("内置 SSD", ssdTemp)
                    tempValue(ssdTemp)
                    dotLabel("外置硬盘", externalTemp)
                    tempValue(externalTemp)
                }
                if model.boardTemp > 0 {
                    GridRow {
                        dotLabel("主板", model.boardTemp)
                        tempValue(model.boardTemp)
                        Color.clear.frame(width: 1, height: 1)
                        Color.clear.frame(width: 1, height: 1)
                    }
                }
            }
        }
    }

    private func dotLabel(_ label: String, _ value: Double) -> some View {
        HStack(spacing: 6) {
            Circle().fill(tempColor(value)).frame(width: 7, height: 7)
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private func tempValue(_ value: Double) -> some View {
        Text(Format.temp(value))
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(tempColor(value))
            .frame(minWidth: 66, alignment: .leading)
    }

    // MARK: 功耗
    private var powerCard: some View {
        Card(title: "功耗（估算）") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.totalWatts > 0 ? String(format: "%.1f W", model.totalWatts) : "--")
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(powerColor(model.totalWatts))
                Text("主机 + 显示器")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("今日 ≈ " + Format.energy(model.energyToday))
                    Text(String(format: "主机 %.1f W · 显示器 %.0f W", s?.wallPower ?? 0, model.monitorNow))
                }
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                GridRow {
                    powerLegend(.orange, "CPU", model.powerBreak.cpu)
                    powerLegend(.purple, "GPU", model.powerBreak.gpu)
                }
                GridRow {
                    powerLegend(.teal, "内存（估）", model.powerBreak.ram)
                    powerLegend(.blue, "硬盘（估）", model.powerBreak.ssd)
                }
                GridRow {
                    powerLegend(Color.gray.opacity(0.6), "其他（估）", model.powerBreak.board)
                    powerLegend(.yellow, "整机（估）", model.powerBreak.wall)
                }
            }
            Text(String(format: "整机 = (CPU+GPU+ANE+内存+硬盘)×1.25 + %.1f W；内存按已用占比、硬盘按吞吐估算；显示器 %@ 按 %.0f W（≈%.0f cd/m² 最大亮度，睡眠 %.1f W，标识 %.1f cd/W）",
                        model.powerBreak.board, DisplayPower.model, model.monitorWatts,
                        DisplayPower.impliedLuminance(for: model.monitorWatts),
                        DisplayPower.standbyWatts, DisplayPower.energyEfficiency))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func powerLegend(_ color: Color, _ name: String, _ value: Double) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(name).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(String(format: "%.2f W", value))
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 进程
    private var processCard: some View {
        Card(title: "进程占用 · Top 6") {
            if model.topCPU.isEmpty && model.topMem.isEmpty {
                Text("采集等待中…").font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CPU").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    if model.topCPU.isEmpty {
                        Text("第二次采样后显示").font(.system(size: 11)).foregroundStyle(.tertiary)
                    } else {
                        ForEach(model.topCPU) { p in
                            row(name: p.name, value: String(format: "%.0f%%", p.cpu),
                                ratio: min(p.cpu / 100, 1), color: loadColor(p.cpu))
                        }
                    }
                    Divider().padding(.vertical, 2)
                    Text("内存").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(model.topMem) { p in
                        row(name: p.name, value: Format.bytes(p.memBytes),
                            ratio: Double(p.memBytes) / Double(max(model.memory.total, 1)) * 5,
                            color: .teal)
                    }
                }
            }
        }
    }

    private func row(name: String, value: String, ratio: Double, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(name)
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 205, alignment: .leading)
            Bar(value: ratio, color: color)
            Text(value)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(color)
                .frame(width: 62, alignment: .trailing)
        }
    }

    // MARK: 存储
    private var diskCard: some View {
        Card(title: "存储") {
            ForEach(model.volumes) { v in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(v.name)
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Text(String(format: "%.0f%% · %@ 可用", v.usedPercent, Format.bytes(v.free)))
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Bar(value: v.usedPercent / 100, color: usageColor(v.usedPercent))
                }
                .padding(.vertical, 2)
            }

            if let v = model.mainVolume, !model.storageBase.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Text("系统盘占用构成")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        if model.storageScanning {
                            ProgressView().controlSize(.mini).scaleEffect(0.7)
                        }
                        Spacer()
                        if let at = model.storageAt {
                            Text("统计于 " + Self.hhmm.string(from: at))
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        Button(model.storageScanning ? "统计中…" : "重新统计") {
                            model.scanStorage(force: true)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.accentColor)
                        .disabled(model.storageScanning)
                    }
                    StorageStackBar(slices: model.storageSlices, capacity: v.total)
                    StorageLegend(slices: model.storageSlices, capacity: v.total,
                                  basis: model.storageUsed, columns: 2)
                    Text("按目录用 du 估算：/Applications、/System、/Library 与 /usr、~/Library、用户文件夹；差额记为「其他」")
                        .font(.system(size: 8))
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 4)
            } else if model.storageScanning {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).scaleEffect(0.7)
                    Text("正在统计系统盘文件构成（首次约 20 秒）")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }

            if model.disks.allSatisfy({ $0.health == nil }) {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle").font(.system(size: 9))
                    Text("SMART 数据读取失败（工具缺失或盘不支持），寿命与写入量暂不可用")
                        .font(.system(size: 9))
                    Spacer()
                }
                .foregroundStyle(.secondary)
            }

            Divider().padding(.vertical, 2)

            ForEach(model.disks) { d in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: d.isInternal ? "internaldrive" : "externaldrive")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(d.name)
                            .font(.system(size: 11))
                            .lineLimit(1)
                        Spacer()
                        if let h = d.health {
                            Text("寿命 \(h.lifeLeft)%")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(healthColor(h.usedPercent))
                        }
                        Text(Format.temp(d.temp ?? 0))
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(tempColor(d.temp ?? 0))
                    }
                    if let h = d.health {
                        Text(String(format: "通电 %d h · 上电 %d 次 · 写入 %@ · 读取 %@ · 掉电 %d · 介质错误 %d",
                                    h.hours, h.cycles,
                                    Format.bytes(UInt64(h.writtenBytes)),
                                    Format.bytes(UInt64(h.readBytes)),
                                    h.unsafeShutdowns, h.mediaErrors))
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }

            VStack(spacing: 4) {
                HStack(spacing: 14) {
                    Text("磁盘").foregroundStyle(.secondary).frame(width: 28, alignment: .leading)
                    Label(Format.bytesPerSec(s?.diskRead ?? 0), systemImage: "arrow.down")
                    Label(Format.bytesPerSec(s?.diskWrite ?? 0), systemImage: "arrow.up")
                    Spacer()
                }
                HStack(spacing: 14) {
                    Text("网络").foregroundStyle(.secondary).frame(width: 28, alignment: .leading)
                    Label(Format.bytesPerSec(s?.netDown ?? 0), systemImage: "arrow.down")
                    Label(Format.bytesPerSec(s?.netUp ?? 0), systemImage: "arrow.up")
                    Spacer()
                }

            Divider().padding(.vertical, 2)
            HStack(spacing: 10) {
                Text("顺序读写")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Button(speedRunning ? "测速中…" : "测速 1 GB") { speedTest() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(speedRunning)
                Spacer()
                if let r = speedResult {
                    if r.ok {
                        Text(String(format: "写 %.0f MB/s · 读 %.0f MB/s", r.writeMBs, r.readMBs))
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                    } else {
                        Text(r.error)
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                    }
                }
            }
            if speedResult == nil {
                Text("写 1 GB 临时文件再读回，F_NOCACHE 绕过缓存，测完自动删除")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }            }
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    // MARK: 硬盘 SMART 全字段
    private func smartItem(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func smartRow(_ l1: String, _ v1: String, _ l2: String, _ v2: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            smartItem(l1, v1)
            smartItem(l2, v2)
        }
    }

    private var smartCard: some View {
        Card(title: "硬盘 SMART · 全字段") {
            ForEach(Array(model.disks.enumerated()), id: \.element.id) { idx, d in
                if idx > 0 { Divider().padding(.vertical, 4) }
                if let h = d.health {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: d.isInternal ? "internaldrive" : "externaldrive")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text(h.modelName.isEmpty ? d.name : h.modelName)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                            Text("· " + (h.location == "Internal" ? "内置" : "外置") + " · " + (h.interface.isEmpty ? "NVMe" : h.interface))
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("寿命剩余 \(h.lifeLeft)%")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(healthColor(h.usedPercent))
                        }

                        smartRow("固件", h.firmware.isEmpty ? "—" : h.firmware,
                                 "NVMe 版本", h.nvmeVersion.isEmpty ? "—" : h.nvmeVersion)
                        smartRow("主控厂商", h.vendorName + (h.vid == 0 ? "" : String(format: " %04X:%04X", h.vid, h.ssvid)),
                                 "命名空间", h.numNamespaces > 0 ? "\(h.numNamespaces) 个" : "—")
                        smartRow("逻辑扇区", h.lbaSize > 0 ? "\(h.lbaSize) B" : "—",
                                 "单次传输上限", h.maxTransferBytes > 0 ? Format.size(h.maxTransferBytes) : "—")
                        smartRow("温度", Format.temp(h.temp),
                                 "临界警告", h.criticalWarning == 0 ? "正常" : String(format: "0x%02X", h.criticalWarning))
                        smartRow("寿命已用", "\(h.usedPercent)%",
                                 "可用备用块", "\(h.spare)%（阈值 \(h.spareThreshold)%）")
                        smartRow("累计写入", Format.bytes(UInt64(h.writtenBytes)),
                                 "累计读取", Format.bytes(UInt64(h.readBytes)))
                        smartRow("主机读命令", commandCount(h.readCommands),
                                 "主机写命令", commandCount(h.writeCommands))
                        smartRow("控制器忙时", "\(Int(h.busyMinutes)) 分钟",
                                 "忙时占比", String(format: "%.2f%%", h.busyRatio * 100))
                        smartRow("通电时长", "\(h.hours) h",
                                 "上电次数", "\(h.cycles) 次")
                        smartRow("平均每次上电", h.hours >= 24 ? String(format: "%.1f h", h.avgOnHours) : "—",
                                 "日均写入（折算）", h.hours >= 24 ? Format.bytes(UInt64(h.dailyWrite)) : "—")
                        smartRow("异常掉电", "\(h.unsafeShutdowns) 次",
                                 "介质错误", "\(h.mediaErrors) 次")
                        smartRow("错误日志条目", "\(h.errorLogEntries) / \(h.errorLogCapacity)",
                                 "额定功耗 PS0", h.maxPowerW > 0 ? String(format: "%.2f W", h.maxPowerW) : "未上报")
                        if h.nsCapacity > 0 {
                            smartRow("命名空间容量", Format.size(h.nsCapacity),
                                     "命名空间已用（盘上报）", String(format: "%@（%.0f%%）", Format.size(h.nsUsed),
                                                      h.nsCapacity > 0 ? h.nsUsed / h.nsCapacity * 100 : 0))
                        }
                    }
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: d.isInternal ? "internaldrive" : "externaldrive")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        Text(d.name).font(.system(size: 11))
                        Spacer()
                        Text("SMART 读取失败").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
            }

            Text("写入/读取按 NVMe 规范 512,000 字节/单位换算；忙时占比、日均写入、平均每次上电为派生值（通电不足 24 h 不显示）；命名空间已用是控制器 NUSE 上报值，Apple 盘常报满。")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        }
    }

    private func commandCount(_ v: Double) -> String {
        if v >= 100_000_000 { return String(format: "%.2f 亿", v / 100_000_000) }
        if v >= 10_000 { return String(format: "%.1f 万", v / 10_000) }
        return String(format: "%.0f", v)
    }

    // MARK: 蓝牙
    /// 充电判断（实测依据）：
    /// 插线时 Transport=USB、BatteryStatusFlags=65；拔线后 Transport=Bluetooth、flags=0。
    /// macOS 没有公开的 “charging” 位，所以用「有线 / flags≠0 / 电量趋势」三个线索推断。
    private func chargeBadge(_ d: HIDDevice) -> (String, Color) {
        // 遥控器只能从 BLE GATT 读电量，充电状态它不上报
        if d.category == "Remote" && d.percent != nil { return ("🔋 电池供电 · BLE 0x180F", .secondary) }
        // 经典蓝牙（老耳机、BT 鼠标）协议里没有 battery 特征，只能诚实标注
        if d.percent == nil { return ("设备不提供电量 · 系统蓝牙里也不显示", .secondary) }
        let wired = d.transport.lowercased() == "usb"
        let hasExternalPower = d.statusFlags != 0
        if wired || hasExternalPower {
            if let p = d.percent, p >= 100 { return ("⚡ 已充满 · 外接电源", .green) }
            return (wired ? "⚡ USB 有线 · 充电中" : "⚡ 外接电源 · 充电中", .green)
        }
        if let delta = model.batteryDelta(d.id) {
            if delta > 0 { return ("⚡ 充电中 ↑\(delta)%", .green) }
            if delta < 0 { return ("🔋 电池供电 ↓\(-delta)%", .secondary) }
        }
        return ("🔋 电池供电 · 未充电", .secondary)
    }

    private func stableText(_ s: TimeInterval) -> String {
        if s < 3600 { return "\(Int(s / 60)) 分钟" }
        if s < 86400 { return String(format: "%.1f 小时", s / 3600) }
        return String(format: "%.1f 天", s / 86400)
    }

    private var bluetoothCard: some View {
        Card(title: "蓝牙设备") {
            if model.devices.isEmpty {
                Text("未检测到带电池的蓝牙设备")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.devices.sorted { ($0.percent ?? 0) < ($1.percent ?? 0) }) { d in
                    HStack(spacing: 8) {
                        Image(systemName: HIDReader.sfSymbol(d.category))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(d.name).font(.system(size: 12)).lineLimit(1)
                            HStack(spacing: 3) {
                                Text(chargeBadge(d).0)
                                    .font(.system(size: 9))
                                    .foregroundStyle(chargeBadge(d).1)
                                if d.category != "Remote" && d.percent != nil {
                                    Text("flags \(d.statusFlags)")
                                        .font(.system(size: 8))
                                        .foregroundStyle(.tertiary)
                                }
                                if let stable = model.batteryStableFor(d.id), stable > 90 {
                                    Text("· 已 \(stableText(stable)) 未变")
                                        .font(.system(size: 8))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        Spacer()
                        Text(d.percent.map { "\($0)%" } ?? "--")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(batteryColor(d.percent ?? 100))
                        Bar(value: Double(d.percent ?? 0) / 100, color: batteryColor(d.percent ?? 100))
                            .frame(width: 72)
                    }
                }
            }
        }
    }

    // MARK: 曲线
    private var chartCard: some View {
        Card(title: "最近 12 分钟 · CPU 使用率 / 温度") {
            HStack(alignment: .top, spacing: 6) {
                axisColumn(["100%", "50%", "0%"], width: 34, color: .accentColor)
                VStack(spacing: 4) {
                    chartPlot
                        .frame(height: 90)
                    HStack(spacing: 0) {
                        Text("-12 分")
                        Spacer()
                        Text("-9")
                        Spacer()
                        Text("-6")
                        Spacer()
                        Text("-3")
                        Spacer()
                        Text("现在")
                    }
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                }
                axisColumn(["53°C", "37°C", "20°C"], width: 36, color: .orange)
            }
            HStack(spacing: 14) {
                Label("CPU 使用率（左轴 0–100%）", systemImage: "minus").foregroundStyle(Color.accentColor)
                Label("温度（右轴 20–53°C）", systemImage: "minus").foregroundStyle(.orange)
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
    }

    /// 带 4×4 网格的绘图区
    private var chartPlot: some View {
        ZStack {
            GeometryReader { g in
                Path { p in
                    for i in 0...4 {
                        let y = g.size.height * CGFloat(i) / 4
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: g.size.width, y: y))
                    }
                    for i in 0...4 {
                        let x = g.size.width * CGFloat(i) / 4
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: g.size.height))
                    }
                }
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.6)
            }
            Sparkline(values: model.history.map(\.cpu), maxValue: 100, color: .accentColor)
            Sparkline(values: model.history.map { $0.cpuTemp > 0 ? min(max(($0.cpuTemp - 20) * 3, 0), 100) : 0 },
                      maxValue: 100, color: .orange.opacity(0.85))
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }

    /// 纵向刻度列：顶部/中部/底部三个标签，与网格线对齐
    private func axisColumn(_ labels: [String], width: CGFloat, color: Color) -> some View {
        GeometryReader { g in
            ForEach(Array(labels.enumerated()), id: \.offset) { idx, text in
                Text(text)
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(color.opacity(0.8))
                    .position(x: g.size.width / 2,
                              y: min(max(yFor(idx, of: labels.count, height: g.size.height), 6),
                                     g.size.height - 6))
            }
        }
        .frame(width: width, height: 90)
    }

    private func yFor(_ i: Int, of n: Int, height: CGFloat) -> CGFloat {
        n > 1 ? height * CGFloat(i) / CGFloat(n - 1) : height / 2
    }

    // MARK: 优化
    private var optimizeCard: some View {
        Card(title: "优化") {
            // 内存
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "memorychip")
                    .font(.system(size: 12)).foregroundStyle(.teal)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text("内存").font(.system(size: 12, weight: .medium))
                    Text(freeNote.isEmpty
                         ? "空闲 \(Format.bytes(model.memory.free)) · 只回收文件缓存，不动 App 已占内存"
                         : freeNote)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(freeing ? "释放中…" : "释放内存") { purgeMemory() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(freeing)
            }

            Divider().opacity(0.4)

            // CPU
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "cpu")
                    .font(.system(size: 12)).foregroundStyle(.orange)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text("CPU").font(.system(size: 12, weight: .medium))
                    Text("按占用排序，可直接结束卡住的进程")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(showHeavy ? "收起" : "查看高占用") { showHeavy.toggle() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            if showHeavy {
                if model.topCPU.isEmpty {
                    Text("等待采样…").font(.system(size: 10)).foregroundStyle(.secondary)
                } else {
                    ForEach(Array(model.topCPU.prefix(5))) { p in
                        HStack(spacing: 8) {
                            Text(p.name)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(String(format: "%.0f%%", p.cpu))
                                .font(.system(size: 11)).monospacedDigit()
                                .foregroundStyle(loadColor(p.cpu))
                            Text(Format.bytes(p.memBytes))
                                .font(.system(size: 10)).monospacedDigit()
                                .foregroundStyle(.secondary)
                            Button("结束") { kill(p) }
                                .buttonStyle(.borderless)
                                .controlSize(.mini)
                                .foregroundStyle(.red)
                        }
                    }
                    Text("发送 SIGTERM：进程自己走退出流程，未保存内容一般不会丢")
                        .font(.system(size: 9)).foregroundStyle(.tertiary)
                }
            }

            Divider().opacity(0.4)

            // 磁盘
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "externaldrive")
                    .font(.system(size: 12)).foregroundStyle(.blue)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text("磁盘").font(.system(size: 12, weight: .medium))
                    Text("缓存 / 日志 / DerivedData，清理走系统废纸篓")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(scanning ? "扫描中…" : (scanned ? "重新扫描" : "扫描")) { scanDisk() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(scanning)
            }
            if scanned {
                if targets.isEmpty {
                    Text("没有可清理的项目").font(.system(size: 10)).foregroundStyle(.secondary)
                } else {
                    ForEach(targets) { t in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.name).font(.system(size: 11))
                                Text(t.note).font(.system(size: 9)).foregroundStyle(.tertiary)
                            }
                            Spacer()
                            Text(t.sizeText)
                                .font(.system(size: 11)).monospacedDigit()
                            Button(t.isTrash ? "清空" : "清理") { cleanOne(t) }
                                .buttonStyle(.borderless)
                                .controlSize(.mini)
                                .foregroundStyle(t.isTrash ? .red : .accentColor)
                        }
                    }
                    HStack(spacing: 8) {
                        Text("合计 ")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        Text(Format.bytes(UInt64(totalCleanable)))
                            .font(.system(size: 11, weight: .medium)).monospacedDigit()
                        Spacer()
                        Button("全部清理") { cleanAll() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                }
            }
            if !diskNote.isEmpty {
                Text(diskNote).font(.system(size: 9)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var totalCleanable: Int64 {
        targets.filter { !$0.isTrash }.reduce(0) { $0 + $1.bytes }
            + (targets.first(where: \.isTrash)?.bytes ?? 0)
    }

    private func confirm(_ title: String, _ info: String, _ ok: String) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        a.alertStyle = .warning
        a.addButton(withTitle: ok)
        a.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }

    private func purgeMemory() {
        guard confirm("释放可回收内存？",
                      "会请求管理员密码执行 purge。它只把文件缓存标记为可回收，App 已占用的内存不会减少，收益通常几百 MB，macOS 自己也会管。",
                      "继续") else { return }
        let before = model.memory.free
        freeing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Optimizer.purge()
            let after = MemoryReader.breakdown().free
            DispatchQueue.main.async {
                freeing = false
                if r.ok {
                    let delta = after > before ? after - before : 0
                    freeNote = "空闲 " + Format.bytes(before) + " → " + Format.bytes(after)
                        + "（+" + Format.bytes(delta) + "）"
                } else {
                    freeNote = "未执行：" + r.message
                }
            }
        }
    }

    private func kill(_ p: ProcessUsage) {
        guard confirm("结束“\(p.name)”？",
                      String(format: "pid %d，当前 CPU %.0f%%，内存 %@。会发送 SIGTERM，进程正常退出。",
                             p.pid, p.cpu, Format.bytes(p.memBytes)),
                      "结束") else { return }
        _ = Optimizer.terminate(pid: p.pid)
    }

    private func scanDisk() {
        scanning = true
        diskNote = ""
        let cands = Optimizer.candidates()
        DispatchQueue.global(qos: .userInitiated).async {
            let res = Optimizer.scan(cands) { _ in }
            DispatchQueue.main.async {
                targets = res.filter { $0.bytes > 0 }
                scanning = false
                scanned = true
            }
        }
    }

    private func cleanOne(_ t: Optimizer.CleanTarget) {
        let warn = t.isTrash
            ? "废纸篓里的内容会被永久删除，不可恢复。"
            : "内容会移到系统废纸篓，之后还能找回。"
        guard confirm("清理“\(t.name)”（\(t.sizeText)）？", warn, t.isTrash ? "清空" : "清理")
        else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Optimizer.clean(t)
            DispatchQueue.main.async {
                targets.removeAll { $0.id == t.id }
                diskNote = "已清理 \(r.removed) 项，释放 " + Format.bytes(UInt64(r.freed))
                    + (r.failed > 0 ? "；\(r.failed) 项被占用，跳过" : "")
            }
        }
    }

    private func cleanAll() {
        guard confirm("清理全部可清理项（\(Format.bytes(UInt64(totalCleanable)))）？",
                      "缓存和日志移到系统废纸篓，废纸篓内容永久删除。正在运行的 App 可能立刻重建缓存。",
                      "全部清理") else { return }
        let list = targets
        DispatchQueue.global(qos: .userInitiated).async {
            var freed: Int64 = 0
            var failed = 0
            for t in list {
                let r = Optimizer.clean(t)
                freed += r.freed
                failed += r.failed
            }
            DispatchQueue.main.async {
                targets = []
                diskNote = "全部完成，释放 " + Format.bytes(UInt64(freed))
                    + (failed > 0 ? "；\(failed) 项失败" : "")
            }
        }
    }

    // MARK: 颜色
    private func loadColor(_ v: Double) -> Color {
        switch v {
        case 0: return .secondary
        case ..<35: return .green
        case ..<70: return .orange
        default: return .red
        }
    }

    private func usageColor(_ v: Double) -> Color {
        switch v {
        case ..<70: return .green
        case ..<85: return .orange
        default: return .red
        }
    }

    private func tempColor(_ t: Double) -> Color {
        switch t {
        case 0: return .secondary
        case ..<55: return .green
        case ..<75: return .orange
        default: return .red
        }
    }

    private func powerColor(_ w: Double) -> Color {
        switch w {
        case 0: return .secondary
        case ..<60: return .green
        case ..<110: return .orange
        default: return .red
        }
    }

    private func batteryColor(_ p: Int) -> Color {
        p <= 15 ? .red : (p <= 35 ? .orange : .green)
    }
}
