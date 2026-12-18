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

        // 经典蓝牙（耳机、鼠标）不上报 BatteryPercent，但也要在卡片里现身，
        // 电量格显示 “—”，并注明是「未上报」而不是「没读到」
        let knownNames = Set(unique.values.map { $0.name })
        let bleAddrs = bluetoothHIDAddresses(out)
        for d in pairedConnected(bleAddresses: bleAddrs) where !knownNames.contains(d.name) {
            unique[d.id] = d
        }
        return Array(unique.values)
    }

    /// ioreg 里 Transport 是蓝牙的 HID 设备地址集合（很多 BLE 鼠标 CoD=0x0，只能靠这个认亲）
    private static func bluetoothHIDAddresses(_ dump: String) -> Set<String> {
        var set: Set<String> = []
        for block in dump.components(separatedBy: "\n+-o ") {
            guard let t = value(block, key: "Transport"), t.contains("Bluetooth") else { continue }
            guard let addr = value(block, key: "DeviceAddress") else { continue }
            set.insert(addr.lowercased())
        }
        return set
    }

    /// 已配对且当前连着的音频/外设类设备（没电量的也返回，percent = nil）
    static func pairedConnected(bleAddresses: Set<String> = []) -> [HIDDevice] {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return [] }
        var out: [HIDDevice] = []
        for d in paired {
            guard d.isConnected(), let addr = d.addressString else { continue }
            let cod = d.classOfDevice
            let major = (cod >> 8) & 0x1F          // 0x04 音频/视频, 0x05 外设
            let name = d.name ?? ""
            guard !name.isEmpty else { continue }
            let lowName = name.lowercased()
            let looksPeripheral = lowName.contains("mouse") || lowName.contains("鼠标")
                || lowName.contains("keyboard") || lowName.contains("键盘")
                || lowName.contains("headphone") || lowName.contains("耳机")
                || lowName.contains("airpods") || lowName.contains("buds")
                || lowName.contains("remote") || lowName.contains("遥控")
            guard major == 0x04 || major == 0x05
                    || bleAddresses.contains(addr.lowercased())
                    || looksPeripheral else { continue }
            let cat = guessCategory(name: name, major: major)
            out.append(HIDDevice(id: addr.lowercased(), category: cat, name: name,
                                 percent: nil, transport: "Bluetooth", statusFlags: 0))
        }
        return out
    }

    /// 名字里带关键词最靠谱；否则按 CoD 大类给个泛称
    private static func guessCategory(name: String, major: UInt32) -> String {
        let n = name.lowercased()
        if n.contains("鼠标") || n.contains("mouse") { return "Mouse" }
        if n.contains("键盘") || n.contains("keyboard") { return "Keyboard" }
        if n.contains("耳机") || n.contains("headphone") || n.contains("airpods")
            || n.contains("buds") || n.contains("earbud") || n.contains("headset") { return "Headphones" }
        if n.contains("遥控") || n.contains("remote") { return "Remote" }
        if n.contains("触控") || n.contains("trackpad") { return "Trackpad" }
        return major == 0x04 ? "Headphones" : "Peripheral"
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
        case "Headphones": return "蓝牙耳机"
        case "Peripheral": return "蓝牙外设"
        default: return "蓝牙外设"
        }
    }

    static func sfSymbol(_ category: String) -> String {
        switch category {
        case "Keyboard": return "keyboard"
        case "Mouse": return "computermouse"
        case "Trackpad": return "rectangle.and.hand.point.up.left"
        case "Remote": return "appletvremote.gen1"
        case "Headphones": return "airpods"
        case "Peripheral": return "computermouse"
        default: return "gamecontroller"
        }
    }

    static func symbol(_ category: String) -> String {
        switch category {
        case "Keyboard": return "⌨️"
        case "Mouse": return "🖱️"
        case "Trackpad": return "🖐️"
        case "Remote": return "🎛️"
        case "Headphones": return "🎧"
        case "Peripheral": return "🔌"
        default: return "🔋"
        }
    }
}
