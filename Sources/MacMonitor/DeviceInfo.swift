import Foundation

/// 设备标识：窗口左上角显示的名字与硬件概要
enum DeviceInfo {
    static var computerName: String {
        Host.current().localizedName ?? ProcessInfo.processInfo.hostName
    }

    private static func sysctlString(_ key: String) -> String {
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var buf = [CChar](repeating: 0, count: size + 1)
        guard sysctlbyname(key, &buf, &size, nil, 0) == 0 else { return "" }
        return String(cString: buf)
    }

    static var modelID: String { sysctlString("hw.model") }
    static var chip: String { sysctlString("machdep.cpu.brand_string") }

    static var memoryGB: Int {
        var mem: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &mem, &size, nil, 0)
        return Int((Double(mem) / 1_073_741_824).rounded())
    }

    static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
    }

    static var subtitle: String {
        var parts: [String] = []
        if !modelID.isEmpty { parts.append(modelID) }
        if !chip.isEmpty { parts.append(chip) }
        if memoryGB > 0 { parts.append("\(memoryGB) GB") }
        parts.append("macOS \(osVersion)")
        return parts.joined(separator: " · ")
    }
}
