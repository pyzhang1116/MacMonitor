import Foundation

/// 显示器音量（DDC/CI，VCP 0x62）——苹果芯片上没有系统音量，只能走 DDC。
/// 复用 m1ddc（brew install m1ddc）：读、写都实测可用。
enum DisplayVolume {

    static var tool: String? {
        ["/opt/homebrew/bin/m1ddc", "/usr/local/bin/m1ddc", "/opt/homebrew/bin/ddcctl"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static var available: Bool { tool != nil }

    private static func run(_ args: [String]) -> String? {
        guard let tool else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// --read-wait：这块屏直接读常常拿到旧值，读前多等 100 ms 稳一些
    private static func get(_ control: String) -> Int? {
        guard let s = run(["--read-wait", "100", "display", "1", "get", control]), let v = Int(s) else { return nil }
        return max(0, min(100, v))
    }

    /// 连读两次都一致才信——这台屏 DDC 读经常回 0 / 100 的假值
    private static func getStable(_ control: String) -> Int? {
        guard let a = get(control) else { return nil }
        Thread.sleep(forTimeInterval: 0.25)
        guard let b = get(control) else { return nil }
        return a == b ? a : nil
    }

    /// 当前音量 0–100，读不到返回 nil
    static func read() -> Int? { getStable("volume") }

    /// 当前亮度 0–100（VCP 0x10 luminance），读不到返回 nil
    static func readBrightness() -> Int? { getStable("luminance") }

    static func writeBrightness(_ value: Int) {
        _ = run(["display", "1", "set", "luminance", "\(max(0, min(100, value)))"])
    }

    static func write(_ value: Int) {
        _ = run(["display", "1", "set", "volume", "\(max(0, min(100, value)))"])
    }

    static func setMuted(_ muted: Bool) {
        // m1ddc: 1 = mute, 2 = unmute（本机实测写入 1 生效）
        _ = run(["display", "1", "set", "mute", muted ? "1" : "2"])
    }
}
