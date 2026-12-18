import Darwin
import Foundation

/// 进程级占用：proc_listpids + proc_pid_rusage（与活动监视器同源）
/// ri_user_time / ri_system_time 是 mach 绝对时间戳，需要 timebase 换算成纳秒
final class ProcessReader {
    private var lastCPU: [Int32: UInt64] = [:]
    private var lastAt: TimeInterval = 0
    private let nsPerTick: Double

    init() {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        nsPerTick = tb.denom == 0 ? 1 : Double(tb.numer) / Double(tb.denom)
    }

    func read(top n: Int = 6) -> (cpu: [ProcessUsage], mem: [ProcessUsage]) {
        let now = Date().timeIntervalSince1970
        let dt = now - lastAt
        // 首次采集没有基线，CPU 差分无意义：本次只返回内存榜
        let hasBaseline = lastAt > 0 && dt > 0.2

        var cpuRows: [ProcessUsage] = []
        var memRows: [ProcessUsage] = []
        var current: [Int32: UInt64] = [:]

        var pids = [pid_t](repeating: 0, count: 4096)
        let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, Int32(pids.count * 4))
        let count = Int(bytes) / MemoryLayout<pid_t>.size
        guard count > 0 else { return ([], []) }

        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0 else { continue }

            var info = rusage_info_current()
            let rc = withUnsafeMutablePointer(to: &info) { ptr -> Int32 in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { p in
                    proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, p)
                }
            }
            guard rc == 0 else { continue }

            let ticks = info.ri_user_time &+ info.ri_system_time
            current[pid] = ticks

            var nameBuf = [CChar](repeating: 0, count: 128)
            proc_name(pid, &nameBuf, 128)
            var name = String(cString: nameBuf)
            if name.isEmpty { name = "pid \(pid)" }

            var cpu: Double = 0
            if hasBaseline, let prev = lastCPU[pid], ticks >= prev {
                let deltaTicks = Double(ticks - prev)
                cpu = deltaTicks * nsPerTick / (dt * 1_000_000_000) * 100
            }

            let usage = ProcessUsage(pid: pid, name: name, cpu: cpu,
                                     memBytes: info.ri_phys_footprint)
            if hasBaseline { cpuRows.append(usage) }
            memRows.append(usage)
        }

        lastCPU = current
        lastAt = now

        // 低于 0.1% 视为噪声，避免菜单里出现一串 0%
        let cpuTop = cpuRows.filter { $0.cpu >= 0.1 }.sorted { $0.cpu > $1.cpu }
        return (Array(cpuTop.prefix(n)),
                Array(memRows.sorted { $0.memBytes > $1.memBytes }.prefix(n)))
    }
}
