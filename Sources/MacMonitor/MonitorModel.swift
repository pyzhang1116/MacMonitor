import Foundation
import SwiftUI

/// UI 数据源：定时后台采样 → 主线程发布
@MainActor
final class MonitorModel: ObservableObject {
    @Published var sample: MetricSample?
    @Published var history: [MetricSample] = []
    @Published var disks: [DiskInfo] = []
    @Published var volumes: [VolumeInfo] = []
    @Published var devices: [HIDDevice] = []
    /// 显示器音量（DDC/CI），读不到为 nil
    @Published private(set) var displayVolume: Int?
    /// 显示器亮度（DDC luminance），读不到为 nil
    @Published private(set) var displayBrightness: Int?
    /// F10/F11/F12 是否接管显示器音量
    @Published var mediaKeysOn: Bool = UserDefaults.standard.bool(forKey: "mediaKeys.on") {
        didSet { UserDefaults.standard.set(mediaKeysOn, forKey: "mediaKeys.on"); applyMediaKeys() }
    }
    /// 辅助功能是否真的生效（每次采样刷新，UI 靠它决定显示「已接管」还是「去授权」）
    @Published private(set) var axTrusted: Bool = MediaKeys.trusted

    private let mediaKeys = MediaKeys()
    private var preMuteVolume: Int = 40
    private var volumeTask: DispatchWorkItem?
    private var brightTask: DispatchWorkItem?
    private var volumeTimer: Timer?
    @Published var coreLoads: [Double] = []
    @Published var boardTemp: Double = 0
    @Published var memory = MemoryBreakdown()
    @Published var topCPU: [ProcessUsage] = []
    @Published var topMem: [ProcessUsage] = []
    @Published var powerBreak = PowerReader.PowerBreakdown()
    @Published var energyToday: Double = 0   // Wh，当天累计估算耗电（主机 + 显示器）
    @Published var monitorEnabled: Bool = Settings.monitorEnabled
    @Published var monitorWatts: Double = Settings.monitorWatts
    @Published var storageBase: [StorageSlice] = []      // 五个目录组（不含「其他」）
    @Published var storageScanning = false
    @Published var storageAt: Date?
    @Published var lastUpdate: Date?
    @Published var collecting = false

    /// 每次更新后回调（状态栏标题、菜单重建）
    var onUpdate: (() -> Void)?

    private let collector = Collector()
    private let logger = HistoryLogger()
    private var timer: Timer?
    private var bleLastRefresh: TimeInterval = 0
    private var lastForEnergy: MetricSample?
    @Published private(set) var interval: TimeInterval = 3

    init() {
        if let c = StorageBreakdown.loadCache() {
            storageBase = c.slices
            storageAt = c.at
        }
        history = logger.load(limit: 240)
        let past = logger.energyToday()
        // 显示器按“有采样的时长”补算当天已用部分
        let monitorWh = monitorEnabled ? monitorWatts * past.awake / 3600 : 0
        energyToday = past.wh + monitorWh
    }

    func start(interval: TimeInterval? = nil) {
        if let interval { self.interval = interval }
        scanStorage()
        refreshDisplayVolume()
        applyMediaKeys()
        volumeTimer?.invalidate()
        let vt = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshDisplayVolume() }
        }
        RunLoop.main.add(vt, forMode: .common)
        volumeTimer = vt
        timer?.invalidate()
        tick()
        let t = Timer(timeInterval: self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// 菜单/面板里切换采样间隔
    func setInterval(_ sec: TimeInterval) {
        start(interval: sec)
        objectWillChange.send()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func tick() {
        if axTrusted != MediaKeys.trusted { axTrusted = MediaKeys.trusted }
        recheckMediaKeys()
        // 蓝牙外设（遥控器等）电量：首轮立刻扫，之后每 60 s 一次
        if bleLastRefresh == 0 || Date().timeIntervalSince1970 - bleLastRefresh > 60 {
            bleLastRefresh = Date().timeIntervalSince1970
            BLEBattery.shared.refresh()
        }
        guard !collecting else { return }
        collecting = true
        DispatchQueue.global(qos: .utility).async { [collector] in
            let snap = collector.collect()
            Task { @MainActor [weak self] in
                self?.apply(snap)
            }
        }
    }

    private func apply(_ snap: Snapshot) {
        collecting = false
        // 用相邻采样的时间差积分估算耗电（Wh）；间隔异常（睡眠/重启）则跳过
        if let prev = lastForEnergy {
            let dt = snap.sample.ts - prev.ts
            if dt > 0, dt < 90 {
                let host = snap.sample.wallPower > 0 ? snap.sample.wallPower : snap.sample.power
                energyToday += (host + monitorNow) * dt / 3600
            }
        }
        lastForEnergy = snap.sample
        sample = snap.sample
        disks = snap.disks
        volumes = snap.volumes
        devices = snap.devices
        noteBattery(snap.devices)
        coreLoads = snap.coreLoads
        boardTemp = snap.boardTemp
        memory = snap.memory
        topCPU = snap.topCPU
        topMem = snap.topMem
        powerBreak = snap.powerBreak
        lastUpdate = Date()

        logger.append(snap.sample)
        history.append(snap.sample)
        if history.count > 240 { history.removeFirst(history.count - 240) }

        onUpdate?()
    }

    // MARK: - 系统盘分类占用

    /// 分类 + 「其他」（整盘已用减去各分类合计），以整盘容量为分母画条
    var storageSlices: [StorageSlice] {
        guard let v = mainVolume else { return storageBase }
        let used = v.total > v.free ? v.total - v.free : 0
        let sum = storageBase.reduce(UInt64(0)) { $0 + $1.bytes }
        var out = storageBase
        if used > sum {
            out.append(StorageSlice(name: "其他", bytes: used - sum, color: .teal))
        }
        return out
    }

    var storageCapacity: UInt64 { mainVolume?.total ?? 0 }

    var storageUsed: UInt64 {
        guard let v = mainVolume else { return 0 }
        return v.total > v.free ? v.total - v.free : 0
    }

    /// 首次启动或缓存超过 30 分钟时后台重扫；force 用于「重新统计」按钮
    func scanStorage(force: Bool = false) {
        if storageScanning { return }
        if !force, !storageBase.isEmpty, let at = storageAt, Date().timeIntervalSince(at) < 1800 { return }
        storageScanning = true
        DispatchQueue.global(qos: .utility).async {
            let slices = StorageBreakdown.scan()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.storageBase = slices
                self.storageAt = Date()
                self.storageScanning = false
                StorageBreakdown.saveCache(slices)
            }
        }
    }

    // MARK: - 显示器功耗

    /// 当前显示器估算功率（未勾选或屏幕睡眠时按待机算）
    var monitorNow: Double {
        monitorEnabled ? DisplayPower.watts(monitorWatts) : 0
    }

    /// 主机 + 显示器
    var totalWatts: Double {
        let host = sample?.wallPower ?? 0
        guard host > 0 else { return 0 }
        return host + monitorNow
    }

    func setMonitorEnabled(_ on: Bool) {
        monitorEnabled = on
        Settings.monitorEnabled = on
    }

    func setMonitorWatts(_ w: Double) {
        monitorWatts = w
        Settings.monitorWatts = w
    }

    // MARK: - 派生显示值

    var memPercent: Double {
        if memory.total > 0 { return memory.usedPercent }
        guard let s = sample, s.memTotal > 0 else { return 0 }
        return Double(s.memUsed) / Double(s.memTotal) * 100
    }

    var internalDisk: DiskInfo? { disks.first { $0.isInternal } }
    var externalDisks: [DiskInfo] { disks.filter { !$0.isInternal } }

    var mainVolume: VolumeInfo? { volumes.first { $0.mountPoint == "/" } }
    var externalVolumes: [VolumeInfo] { volumes.filter { !$0.isInternal } }

    var keyboard: HIDDevice? { devices.first { $0.isKeyboard } }

    // MARK: 显示器音量（DDC/CI）

    func refreshDisplayVolume() {
        guard DisplayVolume.available else { return }
        DispatchQueue.global(qos: .utility).async {
            let v = DisplayVolume.read()
            let b = DisplayVolume.readBrightness()
            DispatchQueue.main.async {
                if let v { self.displayVolume = v }
                if let b, b > 0 { self.displayBrightness = b }
            }
        }
    }

    /// 拖动亮度时防抖，写完 1.2 s 再回读（这块屏 DDC 读有延迟，立即读会拿到旧值）
    func setDisplayBrightness(_ value: Int) {
        displayBrightness = value
        brightTask?.cancel()
        // 写完 1.5 s 再稳读一次校准（MonitorControl 这类工具在后台会抢着改亮度）
        let task = DispatchWorkItem {
            DisplayVolume.writeBrightness(value)
            Thread.sleep(forTimeInterval: 1.5)
            if let real = DisplayVolume.readBrightness() {
                DispatchQueue.main.async { self.displayBrightness = real }
            }
        }
        brightTask = task
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.15, execute: task)
    }

    /// 拖动时防抖，150 ms 内只写最后一次
    func setDisplayVolume(_ value: Int) {
        displayVolume = value
        volumeTask?.cancel()
        let task = DispatchWorkItem { DisplayVolume.write(value) }
        volumeTask = task
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.15, execute: task)
    }

    // MARK: F10/F11/F12 → 显示器音量

    func applyMediaKeys(promptIfNeeded: Bool = true) {
        if mediaKeysOn {
            mediaKeys.onKey = { [weak self] code in
                DispatchQueue.main.async { self?.handleMediaKey(code) }
            }
            if !mediaKeys.start(), promptIfNeeded {
                MediaKeys.requestTrust()   // 只在用户主动打开开关时弹一次
            }
        } else {
            mediaKeys.stop()
        }
    }

    /// 授权是用户去系统设置点的，点完这里几秒内自动接上
    func recheckMediaKeys() {
        guard mediaKeysOn else { return }
        if mediaKeys.running {
            mediaKeys.ensureEnabled()
        } else {
            applyMediaKeys(promptIfNeeded: false)
        }
    }

    /// 弹系统授权框（macOS 会把当前 App 写进辅助功能列表，比手点“+”可靠）
    func requestAccessibility() {
        MediaKeys.requestTrust()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }

    /// 授权/签名变了之后，重启自己让 TCC 重新评估
    func relaunchApp() {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    private func handleMediaKey(_ code: Int32) {
        let cur = displayVolume ?? (DisplayVolume.read() ?? 50)
        switch code {
        case MediaKeys.soundUp:
            if cur > 0 { preMuteVolume = cur }
            setDisplayVolume(min(100, cur + 6))
        case MediaKeys.soundDown:
            if cur > 0 { preMuteVolume = cur }
            setDisplayVolume(max(0, cur - 6))
        case MediaKeys.mute:
            if cur > 0 { preMuteVolume = cur; setDisplayVolume(0) }
            else { setDisplayVolume(max(1, preMuteVolume)) }
        default: break
        }
    }

    // MARK: 外设电量趋势（判断有没有在充）

    @Published private(set) var batteryTrail: [String: [(Date, Int)]] = [:]
    /// 外设电量“上次变化”的时间（跨启动保留，存 UserDefaults）
    @Published private(set) var batteryLastChange: [String: Date] = [:]
    private var batteryLastValue: [String: Int] = [:]
    private var batteryLogURL: URL?

    private func noteBattery(_ list: [HIDDevice]) {
        let now = Date()
        let d0 = UserDefaults.standard
        for d in list {
            guard let p = d.percent else { continue }
            var trail = batteryTrail[d.id] ?? []
            trail.append((now, p))
            while let f = trail.first, now.timeIntervalSince(f.0) > 900 { trail.removeFirst() }
            batteryTrail[d.id] = trail

            let keyValue = "battery.last." + d.id
            let keyTime = "battery.lastAt." + d.id
            if let stored = d0.object(forKey: keyValue) as? Int {
                batteryLastValue[d.id] = stored
                if let t = d0.object(forKey: keyTime) as? Double {
                    batteryLastChange[d.id] = Date(timeIntervalSince1970: t)
                }
            }
            let old = batteryLastValue[d.id]
            if old == nil {
                // 第一次见到：记为“现在”，但不算一次变化
                batteryLastValue[d.id] = p
                batteryLastChange[d.id] = now
                d0.set(p, forKey: keyValue)
                d0.set(now.timeIntervalSince1970, forKey: keyTime)
                appendBatteryLog(id: d.id, percent: p, at: now)
            } else if old != p {
                batteryLastValue[d.id] = p
                batteryLastChange[d.id] = now
                d0.set(p, forKey: keyValue)
                d0.set(now.timeIntervalSince1970, forKey: keyTime)
                appendBatteryLog(id: d.id, percent: p, at: now)
            }
        }
    }

    /// 每次电量变化追加一行 jsonl，便于事后核对“到底多久动一次”
    private func appendBatteryLog(id: String, percent: Int, at date: Date) {
        if batteryLogURL == nil {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                .appendingPathComponent("MacMonitor", isDirectory: true)
            if let base {
                try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                batteryLogURL = base.appendingPathComponent("battery.jsonl")
            }
        }
        guard let url = batteryLogURL else { return }
        let iso = ISO8601DateFormatter()
        let line = "{\"ts\":\"\(iso.string(from: date))\",\"id\":\"\(id.replacingOccurrences(of: "\"", with: ""))\",\"percent\":\(percent)}\n"
        if let data = line.data(using: .utf8) {
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(data); try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
    }

    /// 距上次电量变化多久（秒）；没记录返回 nil
    func batteryStableFor(_ id: String) -> TimeInterval? {
        guard let t = batteryLastChange[id] else { return nil }
        return Date().timeIntervalSince(t)
    }

    /// 最近 ≤15 分钟的电量变化（百分点），样本不足返回 nil
    func batteryDelta(_ id: String) -> Int? {
        guard let trail = batteryTrail[id], trail.count >= 2,
              let f = trail.first, let l = trail.last else { return nil }
        return l.1 - f.1
    }
}
