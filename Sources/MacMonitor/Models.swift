import Foundation

/// 单次系统采样。字段兼容旧版 history-*.jsonl（缺 gpuTemp 时按 0 处理）
struct MetricSample: Codable, Sendable {
    var ts: Double
    var cpu: Double          // %
    var gpu: Double          // %
    var memUsed: UInt64      // 字节
    var memTotal: UInt64     // 字节
    var cpuTemp: Double      // °C
    var gpuTemp: Double      // °C
    var ssdTemp: Double      // °C
    var power: Double        // W（CPU+GPU+ANE 组件功耗）
    var wallPower: Double = 0 // W（整机估算，含基线开销）
    var diskRead: Double     // 字节/秒
    var diskWrite: Double    // 字节/秒
    var netDown: Double      // 字节/秒
    var netUp: Double        // 字节/秒

    enum CodingKeys: String, CodingKey {
        case ts, cpu, gpu, memUsed, memTotal, cpuTemp, gpuTemp, ssdTemp
        case power, wallPower, diskRead, diskWrite, netDown, netUp
    }

    init(ts: Double, cpu: Double, gpu: Double, memUsed: UInt64, memTotal: UInt64,
         cpuTemp: Double, gpuTemp: Double, ssdTemp: Double, power: Double,
         wallPower: Double = 0,
         diskRead: Double, diskWrite: Double, netDown: Double, netUp: Double) {
        self.ts = ts; self.cpu = cpu; self.gpu = gpu
        self.memUsed = memUsed; self.memTotal = memTotal
        self.cpuTemp = cpuTemp; self.gpuTemp = gpuTemp; self.ssdTemp = ssdTemp
        self.power = power
        self.wallPower = wallPower
        self.diskRead = diskRead; self.diskWrite = diskWrite
        self.netDown = netDown; self.netUp = netUp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = try c.decodeIfPresent(Double.self, forKey: .ts) ?? 0
        cpu = try c.decodeIfPresent(Double.self, forKey: .cpu) ?? 0
        gpu = try c.decodeIfPresent(Double.self, forKey: .gpu) ?? 0
        memUsed = try c.decodeIfPresent(UInt64.self, forKey: .memUsed) ?? 0
        memTotal = try c.decodeIfPresent(UInt64.self, forKey: .memTotal) ?? 0
        cpuTemp = try c.decodeIfPresent(Double.self, forKey: .cpuTemp) ?? 0
        gpuTemp = try c.decodeIfPresent(Double.self, forKey: .gpuTemp) ?? 0
        ssdTemp = try c.decodeIfPresent(Double.self, forKey: .ssdTemp) ?? 0
        power = try c.decodeIfPresent(Double.self, forKey: .power) ?? 0
        wallPower = try c.decodeIfPresent(Double.self, forKey: .wallPower) ?? 0
        diskRead = try c.decodeIfPresent(Double.self, forKey: .diskRead) ?? 0
        diskWrite = try c.decodeIfPresent(Double.self, forKey: .diskWrite) ?? 0
        netDown = try c.decodeIfPresent(Double.self, forKey: .netDown) ?? 0
        netUp = try c.decodeIfPresent(Double.self, forKey: .netUp) ?? 0
    }
}

/// 物理硬盘（含温度）
struct DiskInfo: Codable, Sendable, Identifiable {
    var name: String
    var serial: String
    var isInternal: Bool
    var temp: Double?        // °C
    var health: NVMeHealth? = nil
    var readBps: Double = 0
    var writeBps: Double = 0
    var id: String { serial.isEmpty ? name : serial }
}

/// NVMe SMART + Identify 全字段（内置工具直读，普通用户权限即可）
struct NVMeHealth: Codable, Sendable {
    // 静态身份信息（Identify Controller）
    var modelName: String = ""
    var firmware: String = ""
    var nvmeVersion: String = ""
    var interface: String = ""      // Apple Fabric / PCI-Express
    var location: String = ""       // Internal / External
    var vid: Int = 0
    var ssvid: Int = 0
    var numNamespaces: Int = 0
    var powerStates: Int = 0
    var errorLogCapacity: Int = 0   // ELPE
    var maxTransferShift: Int = 0   // MDTS：2^mdts × 4 KB
    var maxPowerW: Double = 0       // 电源状态 0 的额定功耗
    var lbaSize: Int = 0
    var nsCapacity: Double = 0      // 命名空间容量
    var nsUsed: Double = 0          // 命名空间已用

    // SMART / Health Information Log（512 字节，NVMe 1.0c §5.10.1.2）
    var temp: Double = 0
    var usedPercent: Int = 0        // 控制器自报的寿命消耗百分比
    var spare: Int = 0              // 可用备用块
    var spareThreshold: Int = 0     // 备用块阈值
    var criticalWarning: Int = 0
    var hours: Int = 0              // 通电小时
    var cycles: Int = 0             // 上电次数
    var writtenBytes: Double = 0    // 主机累计写入
    var readBytes: Double = 0
    var readCommands: Double = 0    // 主机读命令数
    var writeCommands: Double = 0
    var busyMinutes: Double = 0     // 控制器忙时（分钟）
    var mediaErrors: Int = 0
    var unsafeShutdowns: Int = 0
    var errorLogEntries: Int = 0

    var status: Int = 0             // 0 = 读取成功

    var lifeLeft: Int { max(0, 100 - usedPercent) }

    /// 日均写入（按通电时长折算，安装前的历史也算在内）
    var dailyWrite: Double { hours > 0 ? writtenBytes / (Double(hours) / 24) : 0 }
    /// 平均每次上电持续
    var avgOnHours: Double { cycles > 0 ? Double(hours) / Double(cycles) : 0 }
    /// 控制器忙时占比
    var busyRatio: Double { hours > 0 ? busyMinutes / (Double(hours) * 60) : 0 }
    /// MDTS 换算成字节（2^mdts × 4 KB 最小页）
    var maxTransferBytes: Double { maxTransferShift > 0 ? pow(2, Double(maxTransferShift)) * 4096 : 0 }

    var vendorName: String {
        switch vid {
        case 0x106B: return "Apple"
        case 0x144D: return "Samsung"
        case 0x1344: return "Micron"
        case 0x1E0F: return "Kioxia"
        case 0x1987: return "Phison"
        case 0x1C5C: return "SK hynix"
        case 0x1B96: return "Western Digital"
        case 0x1BB1: return "Seagate"
        case 0xC0A9: return "Micron/Crucial"
        case 0x2646: return "Kingston"
        default: return vid == 0 ? "—" : String(format: "0x%04X", vid)
        }
    }
}

/// 卷 / 分区占用
struct VolumeInfo: Codable, Sendable, Identifiable {
    var name: String
    var mountPoint: String
    var total: UInt64
    var free: UInt64
    var isInternal: Bool
    var usedPercent: Double { total > 0 ? Double(total - free) / Double(total) * 100 : 0 }
    var id: String { mountPoint }
}

/// 蓝牙外设电池
struct HIDDevice: Identifiable, Sendable {
    let id: String
    let category: String      // Keyboard / Mouse / Trackpad / Other
    let name: String
    let percent: Int?
    let transport: String
    let statusFlags: Int

    var isKeyboard: Bool { category == "Keyboard" }
}

/// 一次完整采集结果
struct Snapshot: Sendable {
    var sample: MetricSample
    var disks: [DiskInfo]
    var volumes: [VolumeInfo]
    var devices: [HIDDevice]
    var coreLoads: [Double]
    var boardTemp: Double
    var memory: MemoryBreakdown = MemoryBreakdown()
    var topCPU: [ProcessUsage] = []
    var topMem: [ProcessUsage] = []
    var powerBreak = PowerReader.PowerBreakdown()
}

/// 内存细分（源自 vm_statistics64，字段含义对齐活动监视器）
struct MemoryBreakdown: Sendable {
    var total: UInt64 = 0
    var app: UInt64 = 0         // 应用内存（匿名页）
    var wired: UInt64 = 0       // 联动内存
    var compressed: UInt64 = 0  // 压缩内存
    var cached: UInt64 = 0      // 缓存文件
    var free: UInt64 = 0        // 空闲

    var used: UInt64 { app &+ wired &+ compressed }
    var usedPercent: Double { total > 0 ? Double(used) / Double(total) * 100 : 0 }
}

/// 单进程占用
struct ProcessUsage: Identifiable, Sendable {
    var pid: Int32
    var name: String
    var cpu: Double        // %（100 = 跑满一个核）
    var memBytes: UInt64
    var id: Int32 { pid }
}
