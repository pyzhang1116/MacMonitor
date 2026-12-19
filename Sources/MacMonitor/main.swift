import AppKit

// 换 bundle id 后 UserDefaults 会落到新域，把旧的配置搬过来（只搬一次）
DefaultsMigration.runIfNeeded()

let args = CommandLine.arguments
if args.contains("--dump") {
    CLIDump.run()
    exit(0)
}
if args.contains("--profile") {
    CLIDump.profile()
    exit(0)
}
if args.contains("--sensors") {
    CLIDump.dumpSensors()
    exit(0)
}

if args.contains("--scan-disk") {
    let cands = Optimizer.candidates()
    var total: Int64 = 0
    for c in cands {
        let r = Optimizer.directorySize(c.url)
        total += r.bytes
        print(String(format: "%-12@ %8@ %6d 项  %@", c.name as NSString,
                     Format.bytes(UInt64(r.bytes)) as NSString, r.count, c.url.path))
    }
    print("合计 " + Format.bytes(UInt64(total)))
    exit(0)
}
if args.contains("--storage") {
    let t0 = Date()
    let slices = StorageBreakdown.scan()
    let sum = slices.reduce(UInt64(0)) { $0 + $1.bytes }
    let vol = VolumeReader.volumes().first { $0.mountPoint == "/" }
    let used = vol.map { $0.total - $0.free } ?? 0
    print("=== 系统盘文件构成（du 估算）===")
    for s in slices {
        let share = used > 0 ? Double(s.bytes) / Double(used) * 100 : 0
        print(String(format: "  %-6@ %10@   占已用 %5.1f%%", s.name as NSString,
                     Format.bytes(s.bytes) as NSString, share))
    }
    if used > sum {
        print(String(format: "  %-6@ %10@   占已用 %5.1f%%", "其他" as NSString,
                     Format.bytes(used - sum) as NSString, Double(used - sum) / Double(max(used, 1)) * 100))
    }
    if let v = vol {
        print(String(format: "  整盘 %.1f TB，已用 %@ / 可用 %@，分类合计 %@",
                     Double(v.total) / 1e12, Format.bytes(used) as NSString,
                     Format.bytes(v.free) as NSString, Format.bytes(sum) as NSString))
    }
    print(String(format: "  耗时 %.1f s", Date().timeIntervalSince(t0)))
    exit(0)
}
if args.contains("--speedtest") {
    let mb = args.first(where: { $0.hasPrefix("--size=") }).flatMap { Int($0.dropFirst(7)) } ?? 1024
    let r = DiskSpeed.run(sizeMB: mb)
    if r.ok {
        print(String(format: "顺序写 %.0f MB/s   顺序读 %.0f MB/s   (%d MB, %@)",
                     r.writeMBs, r.readMBs, mb, NSTemporaryDirectory()))
    } else {
        print("测速失败：" + r.error)
        exit(1)
    }
    exit(0)
}
if args.contains("--smart") {
    let map = DiskReader.readHealth()
    if map.isEmpty {
        print("没有读到 SMART 数据：检查 Resources/macmonitor-smartinfo 是否存在且可执行")
    }
    for (serial, h) in map {
        print(String(format: "%@  寿命剩余 %d%%（已用 %d%%）  备用块 %d%%  通电 %d h  上电 %d 次  写入 %@  读取 %@  掉电 %d  介质错误 %d",
                     serial, h.lifeLeft, h.usedPercent, h.spare, h.hours, h.cycles,
                     Format.bytes(UInt64(h.writtenBytes)), Format.bytes(UInt64(h.readBytes)),
                     h.unsafeShutdowns, h.mediaErrors))
    }
    exit(0)
}
if args.contains("--install-login") {
    if LoginItem.enable() {
        print("已写入开机自启动：\(LoginItem.plistURL.path)")
    } else {
        print("写入失败")
        exit(1)
    }
    exit(0)
}
if args.contains("--uninstall-login") {
    LoginItem.disable()
    print("已移除开机自启动")
    exit(0)
}
if args.contains("--preview") {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = PreviewDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // 菜单栏常驻，不占 Dock
    app.run()
}
