import Darwin
import Foundation
import IOKit

// MARK: - CPU 使用率（host_processor_info 差分，含每核）

final class CPUReader {
    private var prevTicks: [[UInt64]]?

    // 顺序固定为 [user, system, idle, nice]，与 CPU_STATE_* 常量对齐
    private let idleIndex = Int(CPU_STATE_IDLE)

    func usage() -> (overall: Double, perCore: [Double]) {
        var numCpu: natural_t = 0
        var info: UnsafeMutablePointer<integer_t>?
        var count: natural_t = 0
        let kern = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCpu, &info, &count)
        guard kern == KERN_SUCCESS, let info = info else { return (0, []) }
        defer {
            let size = vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.size)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let stride = Int(CPU_STATE_MAX)
        var ticks: [[UInt64]] = []
        for i in 0..<Int(numCpu) {
            let base = i * stride
            ticks.append([
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])),
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])),
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])),
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            ])
        }

        guard let prev = prevTicks, prev.count == ticks.count else {
            prevTicks = ticks
            return (0, [])
        }
        prevTicks = ticks

        var dTotal: UInt64 = 0
        var dIdle: UInt64 = 0
        var cores: [Double] = []
        for (i, cur) in ticks.enumerated() {
            let p = prev[i]
            var coreTotal: UInt64 = 0
            for k in 0..<4 { coreTotal += cur[k] &- p[k] }
            let coreIdle = cur[idleIndex] &- p[idleIndex]
            dTotal += coreTotal
            dIdle += coreIdle
            cores.append(coreTotal > 0 ? Double(coreTotal - coreIdle) / Double(coreTotal) * 100 : 0)
        }

        guard dTotal > 0 else { return (0, cores) }
        return (max(0, min(100, Double(dTotal - dIdle) / Double(dTotal) * 100)), cores)
    }
}

// MARK: - 内存

enum MemoryReader: Sendable {
    /// 细分内存占用：应用 / 联动 / 压缩 / 缓存文件 / 空闲
    static func breakdown() -> MemoryBreakdown {
        var out = MemoryBreakdown()
        out.total = UInt64(ProcessInfo.processInfo.physicalMemory)

        var stats = vm_statistics64()
        var count: natural_t = natural_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kern = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kern == KERN_SUCCESS else { return out }
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let page = UInt64(pageSize)

        let active = UInt64(stats.active_count) * page
        let inactive = UInt64(stats.inactive_count) * page
        let wired = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page
        let external = UInt64(stats.external_page_count) * page      // 文件缓存
        let free = (UInt64(stats.free_count) + UInt64(stats.speculative_count)) * page

        out.wired = min(wired, out.total)
        out.compressed = min(compressed, out.total)
        out.cached = min(external, out.total)
        out.free = min(free, out.total)
        // 应用内存 = 活跃 + 非活跃 - 文件缓存（避免和缓存重复计数）
        out.app = active + inactive > external ? active + inactive - external : 0
        return out
    }

    static func usage() -> (used: UInt64, total: UInt64) {
        let total = UInt64(ProcessInfo.processInfo.physicalMemory)
        var stats = vm_statistics64()
        var count: natural_t = natural_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kern = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kern == KERN_SUCCESS else { return (0, total) }
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let page = UInt64(pageSize)
        let active = UInt64(stats.active_count) * page
        let wired = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page
        return (active + wired + compressed, total)
    }
}

// MARK: - 命令执行

enum CommandRunner: Sendable {
    static func output(_ path: String, _ args: [String]) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do { try proc.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

// MARK: - 卷占用率（getmntinfo，按设备去重）

enum VolumeReader: Sendable {
    private static let blacklist: Set<String> = [
        "Data", "Macintosh HD", "Recovery", "Preboot", "VM", "Update", "Home", "BaseSystem"
    ]

    private static func cString<T>(_ tuple: T, capacity: Int) -> String {
        withUnsafePointer(to: tuple) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: capacity) { String(cString: $0) }
        }
    }

    static func volumes() -> [VolumeInfo] {
        var out: [VolumeInfo] = []
        var seen = Set<String>()
        var ptr: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&ptr, MNT_NOWAIT)
        guard count > 0, let list = ptr else { return [] }

        for i in 0..<Int(count) {
            let m = list[i]
            let mount = cString(m.f_mntonname, capacity: Int(MAXPATHLEN))
            let device = cString(m.f_mntfromname, capacity: Int(MAXPATHLEN))
            let fsType = cString(m.f_fstypename, capacity: 16)

            guard ["apfs", "hfs", "exfat", "msdos", "ntfs", "apfs-snapshot"].contains(fsType) else { continue }
            guard !mount.hasPrefix("/System/Volumes") else { continue }
            guard !mount.contains("/tmp-mount-") else { continue }

            var display = "系统盘"
            if mount != "/" {
                guard mount.hasPrefix("/Volumes/") else { continue }
                let name = String(mount.dropFirst("/Volumes/".count))
                if blacklist.contains(name) || name.hasPrefix(".") { continue }
                display = name
            }
            guard !seen.contains(device) else { continue }
            seen.insert(device)

            let bsize = UInt64(m.f_bsize)
            let total = UInt64(m.f_blocks) * bsize
            let free = UInt64(m.f_bavail) * bsize
            guard total > 2_000_000_000 else { continue }

            out.append(VolumeInfo(name: display, mountPoint: mount, total: total, free: free,
                                  isInternal: mount == "/"))
        }
        return out
    }
}
