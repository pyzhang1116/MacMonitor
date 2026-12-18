import Foundation
import CoreBluetooth

/// 读「已连上 Mac 的 BLE 设备」的电池百分比。
///
/// 背景：小米蓝牙语音遥控器这种 BLE HID 遥控器，ioreg 里根本不会出现 `BatteryPercent`
/// （只有走 AppleHS 的键盘/鼠标才有），所以只能回到 GATT：找到已连接的外设，
/// 读 Battery Service(0x180F) 里的 Battery Level(0x2A19)。
///
/// 限制：
/// - 需要「蓝牙」权限（Info.plist 的 NSBluetoothAlwaysUsageDescription 已声明）
/// - 外设必须**当前连着** Mac；断了就读不到（返回 nil，不报错）
/// - 有的遥控器压根没实现 0x180F，那就没辙，只能显示「未上报」
final class BLEBattery: NSObject {

    static let shared = BLEBattery()

    /// 地址/UUID → 电量
    private(set) var percents: [String: Int] = [:]
    /// 地址/UUID → 名称
    private(set) var names: [String: String] = [:]
    private(set) var lastScan = Date(timeIntervalSince1970: 0)
    private(set) var lastError: String?

    private let dictLock = NSLock()

    /// 给采集线程用的快照
    func snapshot() -> [HIDDevice] {
        dictLock.lock()
        let pcts = percents, nms = names
        dictLock.unlock()
        return pcts.map { key, pct in
            HIDDevice(id: key, category: "Remote",
                      name: nms[key] ?? "蓝牙遥控器",
                      percent: pct, transport: "Bluetooth Low Energy", statusFlags: 0)
        }
    }

    /// 最近一次拿到电量的秒数（0 = 从没读到）
    func age() -> TimeInterval {
        dictLock.lock(); let t = lastScan; dictLock.unlock()
        return Date().timeIntervalSince(t)
    }

    private var central: CBCentralManager?
    private var wanted: Set<UUID> = []
    private var kept: [CBPeripheral] = []      // 必须强引用，否则 ARC 一放连接就断
    private let queue = DispatchQueue(label: "local.macmonitor.ble")

    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")
    private static let hidService = CBUUID(string: "1812")

    /// 主动扫一次（异步，结果进 percents/names）
    func refresh() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: queue,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: false])
            return
        }
        guard central?.state == .poweredOn else { return }
        retrieve()
    }

    private func retrieve() {
        guard let c = central else { return }
        var list = c.retrieveConnectedPeripherals(withServices: [Self.batteryService, Self.hidService])
        if list.isEmpty { list = c.retrieveConnectedPeripherals(withServices: [Self.batteryService]) }
        log("已连接外设 \(list.count) 个：" + list.compactMap { $0.name }.joined(separator: "/"))
        for p in list where !wanted.contains(p.identifier) {
            wanted.insert(p.identifier)
            kept.append(p)
            p.delegate = self
            log("\(p.name ?? p.identifier.uuidString) 状态=\(p.state.rawValue)（2=已连接）")
            if p.state == .connected {
                p.discoverServices([Self.batteryService])
            } else {
                c.connect(p, options: nil)
            }
        }
        if list.isEmpty { log("没检索到已连接外设（要么没连，要么蓝牙权限没给）") }
    }

    private static let logURL: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MacMonitor")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ble.log")
    }()

    private func log(_ s: String) {
        let line = ISO8601DateFormatter().string(from: Date()) + " " + s + "\n"
        if let fh = try? FileHandle(forWritingTo: Self.logURL) {
            fh.seekToEndOfFile(); fh.write(Data(line.utf8)); try? fh.close()
        } else {
            try? line.write(to: Self.logURL, atomically: true, encoding: .utf8)
        }
    }
}

extension BLEBattery: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        log("central state=\(c.state.rawValue)")
        if c.state == .poweredOn { retrieve() }
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        log("连上 \(p.name ?? p.identifier.uuidString)")
        p.discoverServices([Self.batteryService])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        lastError = error?.localizedDescription
        log("连不上 \(p.name ?? "?")：\(error?.localizedDescription ?? "?")")
        wanted.remove(p.identifier)
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        log("断开 \(p.name ?? "?")")
        wanted.remove(p.identifier)
        dictLock.lock()
        percents.removeValue(forKey: p.identifier.uuidString)
        dictLock.unlock()
    }
}

extension BLEBattery: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { log("\(p.name ?? "?") discoverServices 报错：\(error.localizedDescription)") }
        let uuids = (p.services ?? []).map { $0.uuid.uuidString }
        log("\(p.name ?? "?") 服务：\(uuids.joined(separator: ","))")
        guard let svc = p.services?.first(where: { $0.uuid == Self.batteryService }) else {
            log("\(p.name ?? "?") 没有 0x180F，读不到电量")
            return
        }
        p.discoverCharacteristics([Self.batteryLevel], for: svc)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard let ch = s.characteristics?.first(where: { $0.uuid == Self.batteryLevel }) else {
            log("\(p.name ?? "?") 没找到 0x2A19")
            return
        }
        if ch.properties.contains(.notify) { p.setNotifyValue(true, for: ch) }
        p.readValue(for: ch)
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let d = ch.value, let first = d.first else { return }
        let key = p.identifier.uuidString
        dictLock.lock()
        percents[key] = Int(first)
        if let n = p.name, !n.isEmpty { names[key] = n }
        lastScan = Date()
        dictLock.unlock()
        log("\(p.name ?? key) 电量 \(first)%")
    }
}
