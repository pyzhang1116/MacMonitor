import Foundation

// MARK: - 网络吞吐（getifaddrs 累计字节差分，避免 netstat 在本机耗时 5s）

import Darwin

final class NetworkReader {
    private var lastDown: UInt64 = 0
    private var lastUp: UInt64 = 0
    private var hasLast = false

    private static func isVirtual(_ iface: String) -> Bool {
        let prefixes = ["lo", "gif", "stf", "utun", "bridge", "anpi", "llw", "awdl",
                        "ipsec", "tap", "tun", "ap1", "io", "vmenet"]
        return prefixes.contains { iface.hasPrefix($0) }
    }

    private static func counters() -> (down: UInt64, up: UInt64) {
        var down: UInt64 = 0
        var up: UInt64 = 0
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return (0, 0) }
        defer { freeifaddrs(first) }

        var cur: UnsafeMutablePointer<ifaddrs>? = first
        while let p = cur {
            let ifa = p.pointee
            defer { cur = ifa.ifa_next }
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  let dataPtr = ifa.ifa_data else { continue }
            let name = String(cString: ifa.ifa_name)
            guard !isVirtual(name) else { continue }
            let d = dataPtr.assumingMemoryBound(to: if_data.self).pointee
            down &+= UInt64(d.ifi_ibytes)
            up &+= UInt64(d.ifi_obytes)
        }
        return (down, up)
    }

    func speed() -> (down: Double, up: Double) {
        let c = Self.counters()
        guard hasLast else {
            lastDown = c.down; lastUp = c.up; hasLast = true
            return (0, 0)
        }
        let dd = Double(c.down &- lastDown)
        let du = Double(c.up &- lastUp)
        lastDown = c.down; lastUp = c.up
        return (max(0, dd), max(0, du))
    }
}

// MARK: - 功耗 / GPU（解析 root powermetrics 守护写出的日志）

enum PowerReader: Sendable {
    static let logPath = "/tmp/macmonitor_power.log"

    /// 只读日志尾部，且取“最后一次出现”的值；否则会一直读到文件开头的旧样本
    private static func recentText(maxBytes: Int = 16000) -> String {
        guard let fh = FileHandle(forReadingAtPath: logPath) else { return "" }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        let offset = size > UInt64(maxBytes) ? size - UInt64(maxBytes) : 0
        try? fh.seek(toOffset: offset)
        let data = fh.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func lastMatch(_ pattern: String, in text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = re.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard let m = matches.last, m.numberOfRanges > 1 else { return nil }
        var groups: [String] = []
        for i in 1..<m.numberOfRanges {
            if let r = Range(m.range(at: i), in: text) { groups.append(String(text[r])) } else { groups.append("") }
        }
        return groups
    }

    static func gpuResidency() -> Double {
        guard let g = lastMatch("GPU HW active residency:\\s*([0-9.]+)%", in: recentText()),
              let v = Double(g[0]) else { return 0 }
        return v
    }

    /// 整机估算：组件功耗（CPU/GPU/ANE）+ 固定开销（内存/SSD/风扇/网卡/VRM 损耗）
    /// 实测校准：Mac mini M6 空载组件约 0.7 W → 整机约 5.4 W，与同类 M 系列 mini 的 4–7 W 区间一致
    struct PowerBreakdown {
        var cpu: Double = 0
        var gpu: Double = 0
        var ane: Double = 0
        var ram: Double = 0        // 估算
        var ssd: Double = 0        // 估算
        /// 主板、风扇、网口、USB 供电、VRM 等固定开销（不含已单列的内存与 SSD）
        var board: Double = 2.9
        /// 供电链路损耗系数
        var lossFactor: Double = 1.25

        /// powermetrics 实测到的部分（CPU+GPU+ANE）
        var total: Double { cpu + gpu + ane }
        /// 全部组件合计（含内存、SSD 估算）
        var componentTotal: Double { cpu + gpu + ane + ram + ssd }
        /// 整机估算功率
        var wall: Double { board + componentTotal * lossFactor }

        /// 旧口径：仅由实测组件推整机（历史记录补算用）
        static func estimateWall(componentTotal: Double) -> Double {
            componentTotal > 0 ? 4.5 + componentTotal * 1.25 : 0
        }

        /// 内存功耗估算：16 GB LPDDR5，按已用占比线性给 0.35–1.25 W
        static func estimateRam(used: UInt64, total: UInt64) -> Double {
            guard total > 0 else { return 0 }
            let ratio = min(1, max(0, Double(used) / Double(total)))
            return 0.35 + 0.9 * ratio
        }

        /// SSD 功耗估算：空闲 0.25 W，随吞吐上浮（≈0.9 mW 每 MB/s），封顶 4 W
        static func estimateSSD(mbPerSec: Double) -> Double {
            min(4.0, 0.25 + max(0, mbPerSec) * 0.0009)
        }
    }

    static func breakdown() -> PowerBreakdown {
        let text = recentText()
        var b = PowerBreakdown()
        func value(_ pattern: String) -> Double {
            guard let g = lastMatch(pattern, in: text), g.count >= 2, let v = Double(g[0]) else { return 0 }
            return g[1] == "mW" ? v / 1000 : v
        }
        b.cpu = value("CPU Power:\\s*([0-9.]+)\\s*(mW|W)")
        b.gpu = value("GPU Power:\\s*([0-9.]+)\\s*(mW|W)")
        b.ane = value("ANE Power:\\s*([0-9.]+)\\s*(mW|W)")
        return b
    }

    static func currentPower() -> Double {
        let text = recentText()
        var power: Double = 0
        for pattern in ["CPU Power:\\s*([0-9.]+)\\s*(mW|W)",
                        "GPU Power:\\s*([0-9.]+)\\s*(mW|W)",
                        "ANE Power:\\s*([0-9.]+)\\s*(mW|W)"] {
            guard let g = lastMatch(pattern, in: text), g.count >= 2, let v = Double(g[0]) else { continue }
            power += g[1] == "mW" ? v / 1000 : v
        }
        return power
    }
}

// MARK: - 格式化

enum Format: Sendable {
    static func bytesPerSec(_ b: Double) -> String {
        if b < 1024 { return String(format: "%.0f B/s", b) }
        if b < 1024 * 1024 { return String(format: "%.1f KB/s", b / 1024) }
        if b < 1024 * 1024 * 1024 { return String(format: "%.1f MB/s", b / (1024 * 1024)) }
        return String(format: "%.2f GB/s", b / (1024 * 1024 * 1024))
    }

    static func bytes(_ n: UInt64) -> String {
        let b = Double(n)
        if b < 1024 * 1024 * 1024 { return String(format: "%.0f MB", b / (1024 * 1024)) }
        if b < 1024 * 1024 * 1024 * 1024 { return String(format: "%.1f GB", b / (1024 * 1024 * 1024)) }
        return String(format: "%.2f TB", b / (1024 * 1024 * 1024 * 1024))
    }

    static func percent(_ v: Double) -> String { String(format: "%.0f%%", v) }

    /// 小于 1 MB 的量也用合适单位（容量/传输上限用）
    static func size(_ b: Double) -> String {
        if b < 1024 { return String(format: "%.0f B", b) }
        if b < 1024 * 1024 { return String(format: "%.0f KB", b / 1024) }
        if b < 1024 * 1024 * 1024 { return String(format: "%.1f MB", b / (1024 * 1024)) }
        if b < 1024 * 1024 * 1024 * 1024 { return String(format: "%.1f GB", b / (1024 * 1024 * 1024)) }
        return String(format: "%.2f TB", b / (1024 * 1024 * 1024 * 1024))
    }

    static func energy(_ wh: Double) -> String {
        wh >= 1000 ? String(format: "%.2f kWh", wh / 1000) : String(format: "%.1f Wh", wh)
    }

    static func temp(_ v: Double) -> String {
        v > 0 ? String(format: "%.1f°C", v) : "—"
    }
}
