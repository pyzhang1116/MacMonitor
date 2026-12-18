import Cocoa
import ApplicationServices

/// 截获 F10/F11/F12（静音/音量-/音量+）改成调显示器 DDC 音量。
/// 需要「辅助功能」权限；没有权限时 tapCreate 返回 nil，不崩，只是不生效。
final class MediaKeys {

    static let soundUp: Int32 = 0
    static let soundDown: Int32 = 1
    static let mute: Int32 = 7

    var onKey: ((Int32) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private(set) var running = false

    static var trusted: Bool { AXIsProcessTrusted() }

    /// 轻量日志：排查「按了没反应」用
    static func log(_ msg: String) {
        let line = ISO8601DateFormatter().string(from: Date()) + " " + msg + "\n"
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MacMonitor")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("mediakeys.log")
        if let fh = try? FileHandle(forWritingTo: url) {
            fh.seekToEndOfFile(); fh.write(Data(line.utf8)); try? fh.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// 弹系统授权（只弹一次，之后要用户自己去设置里勾）
    static func requestTrust() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << NSEvent.EventType.systemDefined.rawValue)
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<MediaKeys>.fromOpaque(refcon).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let t = me.tap { CGEvent.tapEnable(tap: t, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
                    return Unmanaged.passUnretained(event)
                }
                let data = ns.data1
                let code = Int32((data & 0xFFFF0000) >> 16)
                let flags = data & 0x0000FFFF
                let isDown = (flags == 0x0A00)
                guard [MediaKeys.soundUp, MediaKeys.soundDown, MediaKeys.mute].contains(code) else {
                    return Unmanaged.passUnretained(event)
                }
                MediaKeys.log("收到按键 code=\(code) down=\(isDown)")
                if isDown { me.onKey?(code) }
                return nil    // 吞掉，避免系统弹出没人管的音量 HUD
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            MediaKeys.log("tapCreate 失败 trusted=\(MediaKeys.trusted)")
            return false
        }

        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        source = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        running = true
        MediaKeys.log("tap 启动 trusted=\(MediaKeys.trusted)")
        return true
    }

    func stop() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let src = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        tap = nil; source = nil; running = false
    }
}
