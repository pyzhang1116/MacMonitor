import Cocoa
import ApplicationServices

/// 截获 F10/F11/F12（静音/音量-/音量+）改成调显示器 DDC 音量。
/// 需要「辅助功能」权限；没有权限时 tapCreate 返回 nil，不崩，只是不生效。
///
/// 稳定性要点（踩过的坑）：
/// 1. 回调里绝对不能做同步文件 I/O（开文件写日志），否则一次慢就触发
///    tapDisabledByTimeout，macOS 静默把 tap 关掉，表现就是「第一次按有效，之后全哑」。
///    所以日志统一进内存队列，由主线程定时 flush。
/// 2. 除了收 tapDisabledBy* 时立刻重开，执行循环里每 3 s 还会 ensureEnabled() 兜底。
/// 3. 只吞「按下」事件；抬起事件原样放行，避免影响系统状态机。
final class MediaKeys {

    static let soundUp: Int32 = 0
    static let soundDown: Int32 = 1
    static let mute: Int32 = 7

    var onKey: ((Int32) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private(set) var running = false
    private var pending: [String] = []
    private let pendingLock = NSLock()

    static var trusted: Bool { AXIsProcessTrusted() }

    private static let logURL: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MacMonitor")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("mediakeys.log")
    }()

    /// 轻量日志：只在主线程调用，节流后写盘（回调里不要直接调）
    static func log(_ msg: String) {
        guard msg != lastLog else { return }
        lastLog = msg
        write(msg)
    }

    private static var lastLog = ""

    private static func write(_ msg: String) {
        let line = ISO8601DateFormatter().string(from: Date()) + " " + msg + "\n"
        let url = logURL
        if let fh = try? FileHandle(forWritingTo: url) {
            fh.seekToEndOfFile(); fh.write(Data(line.utf8)); try? fh.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// 回调线程只把行塞进队列
    private func enqueue(_ msg: String) {
        pendingLock.lock(); pending.append(msg); pendingLock.unlock()
        DispatchQueue.main.async { [weak self] in self?.flush() }
    }

    private func flush() {
        pendingLock.lock()
        let lines = pending; pending.removeAll()
        pendingLock.unlock()
        guard !lines.isEmpty else { return }
        let text = lines.map { ISO8601DateFormatter().string(from: Date()) + " " + $0 + "\n" }.joined()
        let url = MediaKeys.logURL
        if let fh = try? FileHandle(forWritingTo: url) {
            fh.seekToEndOfFile(); fh.write(Data(text.utf8)); try? fh.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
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
                    me.enqueue("tap 被系统停用(\(type == .tapDisabledByTimeout ? "timeout" : "userInput"))，已重开")
                    return Unmanaged.passUnretained(event)
                }
                guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
                    return Unmanaged.passUnretained(event)
                }
                let data = UInt32(truncatingIfNeeded: ns.data1)
                let code = Int32(truncatingIfNeeded: (data & 0xFFFF0000) >> 16)
                let flags = data & 0x0000FFFF
                let isDown = (flags == 0x0A00)
                guard [MediaKeys.soundUp, MediaKeys.soundDown, MediaKeys.mute].contains(code) else {
                    me.enqueue("其它 sysdef code=\(code) flags=0x\(String(flags, radix: 16))（不处理）")
                    return Unmanaged.passUnretained(event)
                }
                me.enqueue("按键 code=\(code) down=\(isDown) flags=0x\(String(flags, radix: 16))")
                if isDown {
                    me.enqueue("→ 交给 DDC code=\(code)")
                    me.onKey?(code)
                    return nil    // 只吞按下，避免系统弹出没人管的音量 HUD
                }
                return Unmanaged.passUnretained(event)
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

    /// macOS 会因回调超时把 tap 静默关掉，周期性地重新 enable 一次
    func ensureEnabled() {
        if let t = tap, running, !CGEvent.tapIsEnabled(tap: t) {
            CGEvent.tapEnable(tap: t, enable: true)
            MediaKeys.log("tap 曾被关掉，已重新启用")
        }
    }

    func stop() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let src = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        tap = nil; source = nil; running = false
    }
}
