import Foundation
import IOBluetooth

// MARK: - 蓝牙键鼠 / 触控板电量（ioreg BatteryPercent）+ 设备名（IOBluetooth 兜底）

enum HIDReader: Sendable {

    static func read() -> [HIDDevice] {
        let out = CommandRunner.output("/usr/sbin/ioreg", ["-r", "-k", "BatteryPercent", "-l"])
        var devices: [HIDDevice] = []
        let blocks = out.components(separatedBy: "\n+-o ")
        let names = bluetoothNames()

        for block in blocks {
            guard let p = value(block, key: "BatteryPercent"), let percent = Int(p) else { continue }
            let category = value(block, key: "Accessory Category") ?? "Other"
            let product = value(block, key: "Product") ?? ""
            let transport = value(block, key: "Transport") ?? ""
            let address = (value(block, key: "DeviceAddress") ?? value(block, key: "SerialNumber") ?? "").lowercased()
            let flags = Int(value(block, key: "BatteryStatusFlags") ?? "") ?? 0

            var name = product
            if name.isEmpty {
                name = names[address] ?? categoryLabel(category)
            }
            let id = address.isEmpty ? name : address
            devices.append(HIDDevice(id: id, category: category, name: name,
                                     percent: percent, transport: transport, statusFlags: flags))
        }
        // 同地址去重（ioreg 可能重复上报）
        var unique: [String: HIDDevice] = [:]
        for d in devices { unique[d.id] = d }
        return Array(unique.values)
    }

    private static var nameCache: [String: String] = [:]
    private static var nameCacheAt: TimeInterval = 0

    /// 通过 IOBluetooth 拿到已配对设备名，按地址索引（首次调用较慢，缓存 2 分钟）
    private static func bluetoothNames() -> [String: String] {
        let now = Date().timeIntervalSince1970
        if !nameCache.isEmpty, now - nameCacheAt < 120 { return nameCache }
        var map: [String: String] = [:]
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return map }
        for d in paired {
            guard let addr = d.addressString, let name = d.name else { continue }
            map[addr.lowercased()] = name
        }
        if !map.isEmpty {
            nameCache = map
            nameCacheAt = now
        }
        return map
    }

    private static func value(_ block: String, key: String) -> String? {
        let pattern = "\"\(key)\"[ \\t]*=[ \\t]*\"?([^\"\\n]*)\"?"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let match = re.firstMatch(in: block, range: NSRange(block.startIndex..., in: block)),
              match.numberOfRanges > 1,
              let r = Range(match.range(at: 1), in: block) else { return nil }
        let v = String(block[r]).trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }

    static func categoryLabel(_ category: String) -> String {
        switch category {
        case "Keyboard": return "蓝牙键盘"
        case "Mouse": return "蓝牙鼠标"
        case "Trackpad": return "触控板"
        case "Remote": return "蓝牙遥控器"
        default: return "蓝牙外设"
        }
    }

    static func sfSymbol(_ category: String) -> String {
        switch category {
        case "Keyboard": return "keyboard"
        case "Mouse": return "computermouse"
        case "Trackpad": return "rectangle.and.hand.point.up.left"
        case "Remote": return "appletvremote.gen1"
        default: return "gamecontroller"
        }
    }

    static func symbol(_ category: String) -> String {
        switch category {
        case "Keyboard": return "⌨️"
        case "Mouse": return "🖱️"
        case "Trackpad": return "🖐️"
        case "Remote": return "🎛️"
        default: return "🔋"
        }
    }
}
