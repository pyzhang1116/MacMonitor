import Foundation

/// 4.9 换了 bundle id（local.macmonitor.app → com.pyzhang.macmonitor），
/// 顺手把旧域里的偏好搬过来，免得采样间隔、卡片折叠、显示器功耗档位全丢。
enum DefaultsMigration {
    static func runIfNeeded() {
        let d = UserDefaults.standard
        guard d.object(forKey: "migrated.from.old.domain") == nil else { return }
        d.set(true, forKey: "migrated.from.old.domain")

        // 记下新 id，旧域按字面量取
        let oldID = "local.macmonitor.app"
        guard let old = UserDefaults(suiteName: oldID) else { return }
        let dict = old.dictionaryRepresentation()
        var moved = 0
        for (k, v) in dict where !k.hasPrefix("NS") && !k.hasPrefix("AK") && !k.hasPrefix("Apple") {
            if UserDefaults.standard.object(forKey: k) == nil {
                UserDefaults.standard.set(v, forKey: k)
                moved += 1
            }
        }
        UserDefaults.standard.synchronize()
        let line = "migrated \(moved) keys from \(oldID)\n"
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MacMonitor/migrate.log")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? line.write(to: url, atomically: true, encoding: .utf8)
    }
}
