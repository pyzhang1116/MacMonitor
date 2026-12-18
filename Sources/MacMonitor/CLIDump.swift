import Foundation

/// 命令行自检模式：不启动 GUI，直接跑一次采集并打印，方便验证
enum CLIDump {
    static func run() {
        let collector = Collector()
        _ = collector.collect()          // 第一帧只为建立差分基线
        Thread.sleep(forTimeInterval: 1.2)
        let snap = collector.collect()
        let s = snap.sample

        print("=== MacMonitor 采样 ===")
        print(String(format: "CPU    %.1f%%   (%d 核)", s.cpu, snap.coreLoads.count))
        print(String(format: "CPU温度 %.1f°C   GPU温度 %.1f°C   主板 %.1f°C", s.cpuTemp, s.gpuTemp, snap.boardTemp))
        let m = snap.memory
        print(String(format: "内存   %@ / %@  (%.0f%%)", Format.bytes(m.used), Format.bytes(m.total), m.usedPercent))
        print(String(format: "      应用 %@ · 联动 %@ · 压缩 %@ · 缓存 %@ · 空闲 %@",
                     Format.bytes(m.app), Format.bytes(m.wired), Format.bytes(m.compressed),
                     Format.bytes(m.cached), Format.bytes(m.free)))
        let past = HistoryLogger().energyToday()
        let mon = Settings.monitorEnabled ? DisplayPower.watts(Settings.monitorWatts) : 0
        let pb = snap.powerBreak
        print(String(format: "GPU    %.0f%% （GPU 占用）", s.gpu))
        print(String(format: "功耗   CPU %.2f W · GPU %.2f W · ANE %.2f W · 内存 %.2f W(估) · 硬盘 %.2f W(估) · 其他 %.2f W(估)",
                     pb.cpu, pb.gpu, pb.ane, pb.ram, pb.ssd, pb.board))
        print(String(format: "       主机(估) %.1f W   显示器(估) %.1f W   合计 %.1f W   今日 %.1f Wh",
                     s.wallPower, mon, s.wallPower + mon,
                     past.wh + mon * past.awake / 3600))
        print("磁盘读写 ↓ \(Format.bytesPerSec(s.diskRead))  ↑ \(Format.bytesPerSec(s.diskWrite))")
        print("网络     ↓ \(Format.bytesPerSec(s.netDown))  ↑ \(Format.bytesPerSec(s.netUp))")

        print("--- 物理硬盘 ---")
        for d in snap.disks {
            print("  \(d.isInternal ? "内置" : "外置")  \(d.name)  [\(d.serial)]  \(Format.temp(d.temp ?? 0))")
        }

        print("--- 卷占用 ---")
        for v in snap.volumes {
            print(String(format: "  %-24@ %@ / %@  %.0f%%",
                         v.mountPoint as NSString, Format.bytes(v.total - v.free),
                         Format.bytes(v.total), v.usedPercent))
        }

        print("--- 蓝牙设备 ---")
        if snap.devices.isEmpty { print("  （无）") }
        for d in snap.devices {
            print("  [\(d.category)] \(d.name)  \(d.percent.map { "\($0)%" } ?? "--")  \(d.transport)  flags=\(d.statusFlags)")
        }

        print("--- 进程 CPU Top ---")
        for p in snap.topCPU {
            print(String(format: "  %-24@ %5.1f%%  %@", p.name as NSString, p.cpu, Format.bytes(p.memBytes)))
        }
        print("--- 进程 内存 Top ---")
        for p in snap.topMem {
            print(String(format: "  %-24@ %@", p.name as NSString, Format.bytes(p.memBytes)))
        }

        if CommandLine.arguments.contains("--json") {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? enc.encode(s), let str = String(data: data, encoding: .utf8) {
                print("--- JSON ---")
                print(str)
            }
        }
    }

    static func profile() {
        let cpu = CPUReader(); let net = NetworkReader(); let disk = DiskReader()
        let sensors = SensorReader(); let processes = ProcessReader()
        func t(_ label: String, _ body: () -> Void) {
            let t0 = Date()
            body()
            print(String(format: "%-14@ %6.0f ms", label as NSString, Date().timeIntervalSince(t0) * 1000))
        }
        t("cpu") { _ = cpu.usage() }
        t("memory") { _ = MemoryReader.breakdown() }
        t("processes") { _ = processes.read(top: 6) }
        t("net") { _ = net.speed() }
        t("disk") { _ = disk.throughput() }
        t("sensors") { _ = sensors.read() }
        t("smart") { _ = disk.smartTempsCached() }
        t("physical") { _ = disk.physicalDisksCached() }
        t("volumes") { _ = VolumeReader.volumes() }
        t("hid") { _ = HIDReader.read() }
        t("power") { _ = PowerReader.currentPower(); _ = PowerReader.gpuResidency() }
        t("total-second") { let c = Collector(); _ = c.collect() }
    }

    static func dumpSensors() {
        let reader = SensorReader()
        let sensors = reader.read()
        print("=== 原始温度传感器（IOHID） ===")
        for (name, value) in sensors.raw.sorted(by: { $0.0 < $1.0 }) {
            print(String(format: "%-20@ %.2f°C", name as NSString, value))
        }
        print(String(format: "CPU=%.1f°C  GPU=%.1f°C  NAND=%.1f°C  主板=%.1f°C",
                     sensors.cpu, sensors.gpu, sensors.nand, sensors.board))
    }
}
