import Foundation
import IOKit

// MARK: - 磁盘：吞吐（IOKit 统计）+ 物理盘列表 + SMART 温度

final class DiskReader {
    private var lastRead: UInt64 = 0
    private var lastWrite: UInt64 = 0
    private var hasLast = false
    private var lastTimestamp: TimeInterval = 0

    // SMART 与盘符列表变化慢，做 TTL 缓存，避免每 3 秒 fork 一次子进程
    private var smartCache: [String: Double] = [:]
    private var smartAt: TimeInterval = 0
    private var healthCache: [String: NVMeHealth] = [:]
    private var healthAt: TimeInterval = 0
    private var diskCache: [(name: String, serial: String, isInternal: Bool)] = []
    private var diskAt: TimeInterval = 0

    /// 系统级累计读写字节（所有物理盘求和）
    private func totals() -> (read: UInt64, write: UInt64) {
        var read: UInt64 = 0
        var write: UInt64 = 0
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("IOBlockStorageDriver"),
                                           &iterator) == KERN_SUCCESS else { return (0, 0) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let props = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString,
                                                           kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                read &+= (props["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                write &+= (props["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        IOObjectRelease(iterator)
        return (read, write)
    }

    func throughput() -> (read: Double, write: Double) {
        let now = Date().timeIntervalSince1970
        let t = totals()
        defer {
            lastRead = t.read
            lastWrite = t.write
            hasLast = true
            lastTimestamp = now
        }
        guard hasLast else { return (0, 0) }
        let dt = max(0.001, now - lastTimestamp)
        let dr = Double(t.read &- lastRead)
        let dw = Double(t.write &- lastWrite)
        return (max(0, dr / dt), max(0, dw / dt))
    }

    /// 带缓存的 SMART 温度（默认 30 秒）
    func smartTempsCached(ttl: TimeInterval = 30) -> [String: Double] {
        let now = Date().timeIntervalSince1970
        if now - smartAt > ttl || smartCache.isEmpty {
            smartCache = DiskReader.smartTemps()
            smartAt = now
        }
        return smartCache
    }

    /// 带缓存的 NVMe 健康数据（默认 5 分钟，数据变化慢）
    func healthCached(ttl: TimeInterval = 300) -> [String: NVMeHealth] {
        let now = Date().timeIntervalSince1970
        if now - healthAt > ttl || healthCache.isEmpty {
            healthCache = DiskReader.readHealth()
            healthAt = now
        }
        return healthCache
    }

    /// 旧的 root 守护快照路径（v2.9 起不再依赖，仅兼容保留）
    static let healthPath = "/tmp/macmonitor_smart.txt"

    /// 直接调用内置 SMART 工具（普通用户权限即可，约 30 ms）
    static func readHealth() -> [String: NVMeHealth] {
        guard let bin = smartInfoToolPath() else { return [:] }
        let text = CommandRunner.output(bin, [])
        var map: [String: NVMeHealth] = [:]
        for line in text.split(separator: "\n") {
            var h = NVMeHealth()
            var serial = ""
            for field in line.split(separator: "\t") {
                let kv = field.split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { continue }
                let k = String(kv[0])
                let v = String(kv[1])
                switch k {
                case "serial": serial = v
                case "model": h.modelName = v
                case "fw": h.firmware = v
                case "nvme": h.nvmeVersion = v
                case "iface": h.interface = v
                case "location": h.location = v
                case "vid": h.vid = Int(v) ?? 0
                case "ssvid": h.ssvid = Int(v) ?? 0
                case "npss": h.powerStates = (Int(v) ?? 0) + 1
                case "nn": h.numNamespaces = Int(v) ?? 0
                case "elpe": h.errorLogCapacity = (Int(v) ?? 0) + 1
                case "mdts": h.maxTransferShift = Int(v) ?? 0
                case "maxw": h.maxPowerW = Double(v) ?? 0
                case "lba": h.lbaSize = Int(v) ?? 0
                case "nscap": h.nsCapacity = Double(v) ?? 0
                case "nsused": h.nsUsed = Double(v) ?? 0
                case "temp": h.temp = Double(v) ?? 0
                case "used": h.usedPercent = Int(v) ?? 0
                case "spare": h.spare = Int(v) ?? 0
                case "spare_th": h.spareThreshold = Int(v) ?? 0
                case "hours": h.hours = Int(v) ?? 0
                case "cycles": h.cycles = Int(v) ?? 0
                case "written": h.writtenBytes = Double(v) ?? 0
                case "read": h.readBytes = Double(v) ?? 0
                case "rcmd": h.readCommands = Double(v) ?? 0
                case "wcmd": h.writeCommands = Double(v) ?? 0
                case "busy": h.busyMinutes = Double(v) ?? 0
                case "media": h.mediaErrors = Int(v) ?? 0
                case "unsafe": h.unsafeShutdowns = Int(v) ?? 0
                case "errlog": h.errorLogEntries = Int(v) ?? 0
                case "critical": h.criticalWarning = Int(v) ?? 0
                case "status": h.status = Int(v) ?? 0
                default: break
                }
            }
            if !serial.isEmpty, h.status == 0, h.temp > 0 || h.writtenBytes > 0 {
                map[serial] = h
            }
        }
        return map
    }

    static func smartInfoToolPath() -> String? {
        let candidates = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/macmonitor-smartinfo").path,
            URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                .appendingPathComponent("Resources/macmonitor-smartinfo").path,
            FileManager.default.currentDirectoryPath + "/Resources/macmonitor-smartinfo",
            "/usr/local/libexec/macmonitor-smartinfo"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// 带缓存的物理盘列表（默认 60 秒）
    func physicalDisksCached(ttl: TimeInterval = 60) -> [(name: String, serial: String, isInternal: Bool)] {
        let now = Date().timeIntervalSince1970
        if now - diskAt > ttl || diskCache.isEmpty {
            diskCache = DiskReader.physicalDisks()
            diskAt = now
        }
        return diskCache
    }

    /// 物理硬盘清单（内置 / 外置），排除磁盘映像
    static func physicalDisks() -> [(name: String, serial: String, isInternal: Bool)] {
        var result: [(String, String, Bool)] = []
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("IOBlockStorageDevice"),
                                           &iterator) == KERN_SUCCESS else { return [] }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let chars = IORegistryEntryCreateCFProperty(service, "Device Characteristics" as CFString,
                                                           kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                let name = (chars["Product Name"] as? String) ?? ""
                let serial = (chars["Serial Number"] as? String) ?? ""
                if !name.isEmpty, !name.contains("Disk Image") {
                    let isInternal = name.hasPrefix("APPLE SSD") || name.contains("Apple Fabric")
                    if !result.contains(where: { $0.0 == name && $0.1 == serial }) {
                        result.append((name, serial, isInternal))
                    }
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        IOObjectRelease(iterator)
        return result
    }

    /// 温度：优先内置 SMART 工具（NVMe SMART，需要 root 才能读原始数据，工具本身已带权限方案）
    static func smartTemps() -> [String: Double] {
        guard let bin = smartToolPath() else { return [:] }
        let out = CommandRunner.output(bin, [])
        var map: [String: Double] = [:]
        for line in out.split(separator: "\n") {
            let f = line.split(separator: " ")
            // 格式：SMART Internal 24.9 0 02f250a81a3ba02e
            guard f.count >= 3, f[0] == "SMART", let temp = Double(f[2]), temp > 0 else { continue }
            let serial = f.count >= 5 ? String(f[4]) : String(f[1])
            map[serial] = temp
            if f[1] == "Internal" { map["__internal__"] = temp }
            if f[1] == "External" { map["__external__"] = temp }
        }
        return map
    }

    static func smartToolPath() -> String? {
        let candidates = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/macmonitor-smart").path,
            URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                .appendingPathComponent("Resources/macmonitor-smart").path,
            FileManager.default.currentDirectoryPath + "/Resources/macmonitor-smart",
            "/usr/local/libexec/macmonitor-smart"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
