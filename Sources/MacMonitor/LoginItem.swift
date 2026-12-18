import Foundation

/// 开机自启动：写入 ~/Library/LaunchAgents 的 LaunchAgent（不依赖 Xcode / SMAppService 签名要求）
enum LoginItem {
    static let label = "local.macmonitor.app"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    /// 以 plist 是否指向当前 App 路径为准，避免残留的旧路径（如老版本装在 Downloads）被误判为已开启
    static var isEnabled: Bool {
        guard let text = try? String(contentsOf: plistURL, encoding: .utf8) else { return false }
        return text.contains(executablePath)
    }

    static var executablePath: String {
        if let url = Bundle.main.executableURL?.resolvingSymlinksInPath() { return url.path }
        return CommandLine.arguments[0]
    }

    @discardableResult
    static func enable() -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: plistURL.deletingLastPathComponent(),
                                withIntermediateDirectories: true)
        let exe = executablePath
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key><string>\(label)</string>
            <key>ProgramArguments</key>
            <array><string>\(exe)</string></array>
            <key>RunAtLoad</key><true/>
            <key>KeepAlive</key><false/>
            <key>ProcessType</key><string>Interactive</string>
            <key>LimitLoadToSessionType</key><string>Aqua</string>
            <key>StandardOutPath</key><string>/dev/null</string>
            <key>StandardErrorPath</key><string>/dev/null</string>
        </dict>
        </plist>
        """
        // 先卸掉同名的旧任务（老版本可能注册过指向其它路径的 open -a）
        _ = run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
        guard (try? xml.write(to: plistURL, atomically: true, encoding: .utf8)) != nil else { return false }
        // 允许该 Label 在登录时加载（之前被 disable 过也能恢复）
        _ = run("/bin/launchctl", ["enable", "gui/\(getuid())/\(label)"])
        return isEnabled
    }

    static func disable() {
        _ = run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
        try? FileManager.default.removeItem(at: plistURL)
    }

    @discardableResult
    private static func run(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}
