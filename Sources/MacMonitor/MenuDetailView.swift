import SwiftUI

/// 点菜单栏图标直接弹出这块面板（不用开窗口）
struct MenuPanel: View {
    @ObservedObject var model: MonitorModel
    var onDetail: () -> Void = {}
    var onCopy: () -> Void = {}
    var onQuit: () -> Void = {}

    @State private var showProcs = false
    @State private var loginOn = LoginItem.isEnabled

    private var s: MetricSample? { model.sample }
    private var cores: Int { ProcessInfo.processInfo.activeProcessorCount }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            header
            cpuRow
            memoryRow
            tempRow
            powerRow
            storageRow
            chartRow
            processSection
            settingsSection
            footer
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(width: 380, alignment: .leading)
    }

    // MARK: 进程（原右键菜单里的「占用最高的进程」）

    private var processSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showProcs.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text("占用最高的进程")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("Top 3")
                        .font(.system(size: 8))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                    Image(systemName: showProcs ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showProcs {
                ForEach(model.topCPU.prefix(3)) { p in
                    procRow(p.name, String(format: "%.0f%%", p.cpu), loadColor(p.cpu))
                }
                ForEach(model.topMem.prefix(3)) { p in
                    procRow(p.name, Format.bytes(p.memBytes), .cyan)
                }
            }
        }
    }

    private func procRow(_ name: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Text(shortName(name))
                .font(.system(size: 9))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 9, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    private func shortName(_ n: String) -> String {
        n.count > 28 ? String(n.prefix(27)) + "…" : n
    }

    // MARK: 设置（原右键菜单，现在直接放在面板里）

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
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
                .frame(width: 176)
                Spacer(minLength: 0)
                Toggle("开机启动", isOn: $loginOn)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 9))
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
                    .font(.system(size: 9))
                Picker("", selection: Binding(get: { model.monitorWatts },
                                             set: { model.setMonitorWatts($0) })) {
                    ForEach(DisplayPower.presets, id: \.self) { w in
                        Text("\(Int(w)) W").tag(w)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 176)
                .disabled(!model.monitorEnabled)
                Spacer(minLength: 0)
            }
            Text("\(DisplayPower.model) · 能源效率 " + String(format: "%.1f", DisplayPower.energyEfficiency) + " cd/W"
                 + (model.monitorEnabled ? "" : " · 当前未计入"))
                .font(.system(size: 8))
                .foregroundStyle(.tertiary)
                .padding(.leading, 36)
        }
    }

    private func settingLabel(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
            .frame(width: 30, alignment: .leading)
    }

    // MARK: 底部操作

    private var footer: some View {
        VStack(spacing: 6) {
            Divider()
            HStack(spacing: 8) {
                Button("详细窗口") { onDetail() }
                Button("复制快照") { onCopy() }
                Button("重新统计") { model.scanStorage(force: true) }
                    .disabled(model.storageScanning)
                Spacer(minLength: 4)
                Button("退出") { onQuit() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(.system(size: 11))
            Text("设置项都在本面板里 · ⌘I 打开详细窗口 · 再点图标关闭")
                .font(.system(size: 8))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: 抬头

    private var header: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "gauge.with.dots.needle.50percent")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text("Mac 状态监控")
                        .font(.system(size: 12, weight: .semibold))
                    Text("v" + appVersion)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
                Text(DeviceInfo.computerName + " · " + DeviceInfo.subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 2)
            if let h = model.disks.first(where: { $0.isInternal })?.health {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("SSD 寿命 \(h.lifeLeft)%")
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(h.usedPercent < 60 ? .green : (h.usedPercent < 85 ? .orange : .red))
                    Text("写入 " + Format.bytes(UInt64(h.writtenBytes)))
                        .font(.system(size: 8))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    }

    private func tag(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 30, alignment: .leading)
    }

    // MARK: CPU

    private var cpuRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                tag("CPU")
                Text(s.map { String(format: "%.0f%%", $0.cpu) } ?? "—")
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(loadColor(s?.cpu ?? 0))
                Text("\(cores) 核")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Spacer()
                if let t = s?.cpuTemp, t > 0 {
                    Text("温度 " + Format.temp(t))
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(tempColor(t))
                }
                if let g = s?.gpu {
                    Text(String(format: "GPU %.0f%%", g))
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 2) {
                ForEach(Array(model.coreLoads.prefix(cores).enumerated()), id: \.offset) { _, v in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(loadColor(v).opacity(v < 1 ? 0.25 : 1))
                        .frame(height: 5)
                }
            }
        }
    }

    // MARK: 内存

    private var memoryRow: some View {
        let m = model.memory
        let slices: [(String, UInt64, Color)] = m.total > 0
            ? [("应用", m.app, .blue), ("联动", m.wired, .purple),
               ("压缩", m.compressed, .orange), ("缓存", m.cached, .teal),
               ("空闲", m.free, Color.primary.opacity(0.16))]
            : []
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                tag("内存")
                Text("\(Format.bytes(m.used)) / \(Format.bytes(m.total))")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                Text(String(format: "%.0f%%", model.memPercent))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(usageColor(model.memPercent))
                Spacer()
                Text("已用")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
            if m.total > 0 {
                SegmentedBar(segments: slices.enumerated().map {
                    SegmentedBar.Segment(id: $0.offset, value: Double($0.element.1), color: $0.element.2)
                }, total: Double(m.total))
                HStack(spacing: 9) {
                    ForEach(Array(slices.enumerated()), id: \.offset) { _, it in
                        HStack(spacing: 3) {
                            Circle().fill(it.2).frame(width: 5, height: 5)
                            Text(it.0).foregroundStyle(.secondary)
                            Text(Format.bytes(it.1)).monospacedDigit()
                        }
                        .font(.system(size: 8))
                        .lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: 温度

    private var tempRow: some View {
        let items: [(String, Double)] = {
            var out: [(String, Double)] = []
            if let t = s?.cpuTemp, t > 0 { out.append(("CPU", t)) }
            if let t = s?.gpuTemp, t > 0 { out.append(("GPU", t)) }
            for d in model.disks {
                if let t = d.temp { out.append((d.isInternal ? "内置盘" : "外置盘", t)) }
            }
            if model.boardTemp > 0 { out.append(("主板", model.boardTemp)) }
            return out
        }()
        return VStack(alignment: .leading, spacing: 3) {
            if let first = items.first {
                HStack(spacing: 5) {
                    tag("温度")
                    chip(first)
                    ForEach(Array(items.dropFirst().prefix(2).enumerated()), id: \.offset) { _, it in
                        chip(it)
                    }
                    Spacer(minLength: 0)
                }
            }
            if items.count > 3 {
                HStack(spacing: 5) {
                    Color.clear.frame(width: 30, height: 1)
                    ForEach(Array(items.dropFirst(3).enumerated()), id: \.offset) { _, it in
                        chip(it)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func chip(_ it: (String, Double)) -> some View {
        HStack(spacing: 3) {
            Text(it.0).foregroundStyle(.secondary)
            Text(Format.temp(it.1))
                .monospacedDigit()
                .foregroundStyle(tempColor(it.1))
        }
        .font(.system(size: 9))
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.primary.opacity(0.05)))
    }

    // MARK: 功耗

    private var powerRow: some View {
        let pb = model.powerBreak
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                tag("功耗")
                Text(String(format: "≈ %.1f W", model.totalWatts))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
                Text("主机 + 显示器（估算）")
                    .font(.system(size: 8))
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("今日 " + Format.energy(model.energyToday))
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 9) {
                ForEach(Array([("CPU", pb.cpu), ("GPU", pb.gpu), ("ANE", pb.ane),
                               ("内存", pb.ram), ("硬盘", pb.ssd), ("其他", pb.board)].enumerated()),
                        id: \.offset) { _, it in
                    Text(String(format: "%@ %.2f", it.0, it.1))
                        .font(.system(size: 8))
                        .monospacedDigit()
                        .foregroundStyle(it.0 == "内存" || it.0 == "硬盘" || it.0 == "其他" ? .tertiary : .secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 9) {
                Text(String(format: "主机 %.1f W", s?.wallPower ?? 0))
                Text(String(format: "%@ %.0f W", DisplayPower.model, model.monitorNow))
                if let v = model.mainVolume {
                    Text(String(format: "系统盘 %.0f%%", v.usedPercent))
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 8))
            .monospacedDigit()
            .foregroundStyle(.tertiary)
        }
    }

    // MARK: 存储分类

    private var storageRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                tag("存储")
                if let v = model.mainVolume {
                    Text(String(format: "%.0f%% 已用 · %@ 可用", v.usedPercent, Format.bytes(v.free)))
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                } else {
                    Text("读取中…").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer()
                if model.storageScanning {
                    Text("统计中…")
                        .font(.system(size: 8))
                        .foregroundStyle(.tertiary)
                } else if let at = model.storageAt {
                    Text("占已用 · 统计于 " + DetailView.hhmm.string(from: at))
                        .font(.system(size: 8))
                        .foregroundStyle(.tertiary)
                }
            }
            if model.storageBase.isEmpty {
                Text("文件构成统计中（首次约 20 秒）")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            } else {
                StorageStackBar(slices: model.storageSlices, capacity: model.storageCapacity)
                StorageLegend(slices: model.storageSlices, capacity: model.storageCapacity,
                              basis: model.storageUsed, columns: 2, font: 9)
            }
        }
    }

    // MARK: 曲线

    private var chartRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                tag("12 分")
                Text("CPU 使用率")
                    .font(.system(size: 8))
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("100%")
                    .font(.system(size: 7))
                    .foregroundStyle(.tertiary)
            }
            Sparkline(values: model.history.map(\.cpu), maxValue: 100, color: .green)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.primary.opacity(0.04))
                )
        }
    }

    // MARK: 配色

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
}
