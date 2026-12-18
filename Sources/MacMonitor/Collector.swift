import Foundation

/// 后台串行采集：保护差分状态，避免阻塞主线程
final class Collector: @unchecked Sendable {
    private let queue = DispatchQueue(label: "macmonitor.collector")
    private let cpu = CPUReader()
    private let net = NetworkReader()
    private let disk = DiskReader()
    private let sensors = SensorReader()
    private let processes = ProcessReader()
    private var warmed = false

    func collect() -> Snapshot {
        queue.sync {
            // 第一帧只有基线，直接用 0 会闪一下；先预热 250ms 拿到真实差分
            if !warmed {
                _ = cpu.usage()
                _ = disk.throughput()
                _ = net.speed()
                Thread.sleep(forTimeInterval: 0.25)
                warmed = true
            }
            let cpuUsage = cpu.usage()
            let mem = MemoryReader.breakdown()
            let procs = processes.read(top: 6)
            let netSpeed = net.speed()
            let diskT = disk.throughput()
            let sensor = sensors.read()
            let smart = disk.smartTempsCached()
            let health = disk.healthCached()
            let physical = disk.physicalDisksCached()

            // 内置盘温度：SMART 优先，退化为 IOHID NAND 传感器
            var internalTemp = smart["__internal__"] ?? 0
            if internalTemp == 0 { internalTemp = sensor.nand }

            var disks: [DiskInfo] = physical.map { d in
                var temp = smart[d.serial]
                if temp == nil, d.isInternal, internalTemp > 0 { temp = internalTemp }
                return DiskInfo(name: d.name, serial: d.serial, isInternal: d.isInternal,
                                temp: temp, health: health[d.serial])
            }

            // 有 SMART 但没匹配到型号的外置盘，也补一条（只显示序列号后 6 位）
            for (key, temp) in smart where !key.hasPrefix("__") {
                if !disks.contains(where: { $0.serial == key }) {
                    let suffix = String(key.suffix(6))
                    disks.append(DiskInfo(name: "外置硬盘 \(suffix)", serial: key,
                                          isInternal: false, temp: temp, health: health[key]))
                }
            }

            var power = PowerReader.breakdown()
            power.ram = PowerReader.PowerBreakdown.estimateRam(used: mem.used, total: mem.total)
            power.ssd = PowerReader.PowerBreakdown.estimateSSD(mbPerSec: (diskT.read + diskT.write) / (1024 * 1024))
            let sample = MetricSample(
                ts: Date().timeIntervalSince1970,
                cpu: cpuUsage.overall,
                gpu: PowerReader.gpuResidency(),
                memUsed: mem.used,
                memTotal: mem.total,
                cpuTemp: sensor.cpu,
                gpuTemp: sensor.gpu,
                ssdTemp: internalTemp,
                power: power.total,
                wallPower: (power.wall * 10).rounded() / 10,
                diskRead: diskT.read,
                diskWrite: diskT.write,
                netDown: netSpeed.down,
                netUp: netSpeed.up
            )

            return Snapshot(sample: sample,
                            disks: disks,
                            volumes: VolumeReader.volumes(),
                            devices: Self.mergeDevices(HIDReader.read() + BLEBattery.shared.snapshot()),
                            coreLoads: cpuUsage.perCore,
                            boardTemp: sensor.board,
                            memory: mem,
                            topCPU: procs.cpu,
                            topMem: procs.mem,
                            powerBreak: power)
        }
    }

    /// 同一台设备可能被 ioreg / IOBluetooth / BLE 各报一次：按名字合并，优先保留有电量的
    static func mergeDevices(_ list: [HIDDevice]) -> [HIDDevice] {
        var byName: [String: HIDDevice] = [:]
        for d in list {
            if let old = byName[d.name] {
                if old.percent == nil, d.percent != nil { byName[d.name] = d }
            } else {
                byName[d.name] = d
            }
        }
        return Array(byName.values)
    }
}
