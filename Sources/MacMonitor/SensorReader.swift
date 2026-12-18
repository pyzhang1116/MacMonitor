import Foundation
import CoreFoundation

// MARK: - Apple Silicon 温度传感器（IOHIDEventSystem，免 root）
// 私有符号，链接 IOKit 即可使用；M 系列芯片的温度服务由 IOHIDEventSystem 暴露：
//   PMU  tdie*  → CPU 核心簇二极管温度
//   PMU2 tdie*  → GPU 二极管温度
//   NAND CHx temp → 内置 NVMe 颗粒温度
//   tdev*       → 主板/设备温度
//   tcal        → 校准基准值（不是真实温度，必须排除）

@_silgen_name("IOHIDEventSystemClientCreateWithType")
private func hidClientCreate(_ allocator: CFAllocator?, _ type: Int32, _ options: CFDictionary?) -> CFTypeRef?
@_silgen_name("IOHIDEventSystemClientCopyServices")
private func hidCopyServices(_ client: CFTypeRef) -> CFArray?
@_silgen_name("IOHIDServiceClientCopyProperty")
private func hidCopyProperty(_ service: CFTypeRef, _ key: CFString) -> CFTypeRef?
@_silgen_name("IOHIDServiceClientCopyEvent")
private func hidCopyEvent(_ service: CFTypeRef, _ type: Int64, _ options: Int32, _ timestamp: Int64) -> CFTypeRef?
@_silgen_name("IOHIDEventGetFloatValue")
private func hidEventFloat(_ event: CFTypeRef, _ field: Int32) -> Double

private let kHIDEventTypeTemperature: Int64 = 15
private let kHIDEventFieldTemperature: Int32 = 15 << 16
private let kHIDClientTypeMonitor: Int32 = 1

struct Sensors: Sendable {
    var cpu: Double = 0
    var gpu: Double = 0
    var nand: Double = 0
    var board: Double = 0
    var cpuMin: Double = 0
    var raw: [(String, Double)] = []
}

final class SensorReader: @unchecked Sendable {
    private var client: CFTypeRef?

    private func ensureClient() -> CFTypeRef? {
        if let c = client { return c }
        guard let c = hidClientCreate(kCFAllocatorDefault, kHIDClientTypeMonitor, nil) else { return nil }
        client = c
        return c
    }

    func read() -> Sensors {
        var out = Sensors()
        guard let client = ensureClient(),
              let services = hidCopyServices(client) as? [CFTypeRef] else { return out }

        var cpuValues: [Double] = []
        var gpuValues: [Double] = []
        var nandValues: [Double] = []
        var boardValues: [Double] = []

        for service in services {
            guard let event = hidCopyEvent(service, kHIDEventTypeTemperature, 0, 0) else { continue }
            let value = hidEventFloat(event, kHIDEventFieldTemperature)
            guard value > 1, value < 150 else { continue }

            var product = ""
            if let p = hidCopyProperty(service, "Product" as CFString) {
                product = (p as? String) ?? ""
            }
            guard !product.isEmpty else { continue }
            if product.contains("tcal") { continue }   // 校准值，约 52°C 恒定，不能当温度
            out.raw.append((product, value))

            if product.hasPrefix("PMU2") {
                if product.contains("tdie") { gpuValues.append(value) }
            } else if product.hasPrefix("PMU") {
                if product.contains("tdie") { cpuValues.append(value) }
            }
            if product.contains("NAND") { nandValues.append(value) }
            if product.contains("tdev") { boardValues.append(value) }
        }

        out.cpu = cpuValues.max() ?? 0
        out.cpuMin = cpuValues.min() ?? 0
        out.gpu = gpuValues.max() ?? 0
        out.nand = nandValues.max() ?? 0
        out.board = boardValues.max() ?? 0
        return out
    }
}
