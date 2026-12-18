import Foundation

/// 安装/卸载需要 root 的采集守护（功耗 powermetrics、硬盘 NVMe SMART）
/// 走 osascript 的 administrator privileges，系统会弹密码/触控 ID
enum HelperInstaller {
    static let powerLog = "/tmp/macmonitor_power.log"

    static var powerReady: Bool { FileManager.default.fileExists(atPath: powerLog) }
    /// v2.9：SMART 由内置工具直读，不再需要 root 守护
    static var smartReady: Bool { true }
    static var ready: Bool { powerReady }

    private static func runScript(_ name: String) -> Bool {
        guard let path = Bundle.main.url(forResource: name, withExtension: nil)?.path
                ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                    .deletingLastPathComponent()
                    .appendingPathComponent("Resources/\(name)").path as String?,
              FileManager.default.fileExists(atPath: path) else { return false }
        let quoted = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let escaped = quoted.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "do shell script \"\(escaped)\" with administrator privileges"]
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    @discardableResult
    static func install() -> Bool { runScript("install-power.sh") }

    @discardableResult
    static func uninstall() -> Bool { runScript("uninstall-power.sh") }
}
