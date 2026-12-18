import AppKit
import Darwin
import Foundation

/// 优化动作：内存（purge）、CPU（结束进程）、磁盘（缓存/日志移到废纸篓）
/// 安全边界：只操作白名单目录里的子项；删文件一律走系统废纸篓（可恢复），只有清空废纸篓是永久删除
enum Optimizer {

    // MARK: - 磁盘清理

    struct CleanTarget: Identifiable, Sendable {
        var id: String { url.path }
        var name: String
        var url: URL
        var note: String
        /// 废纸篓：清空 = 永久删除；其余 = 移到废纸篓
        var isTrash: Bool = false
        var bytes: Int64 = 0
        var itemCount: Int = 0

        var sizeText: String {
            bytes > 0 ? Format.bytes(UInt64(bytes)) : "空"
        }
    }

    static func candidates() -> [CleanTarget] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let lib = home.appendingPathComponent("Library", isDirectory: true)
        let all: [CleanTarget] = [
            CleanTarget(name: "用户缓存", url: lib.appendingPathComponent("Caches"),
                        note: "各 App 缓存，删了会重建"),
            CleanTarget(name: "用户日志", url: lib.appendingPathComponent("Logs"),
                        note: "崩溃与调试日志"),
            CleanTarget(name: "Xcode 派生数据",
                        url: lib.appendingPathComponent("Developer/Xcode/DerivedData"),
                        note: "下次编译自动重建"),
            CleanTarget(name: "模拟器缓存",
                        url: lib.appendingPathComponent("Developer/CoreSimulator/Caches"),
                        note: "iOS 模拟器运行缓存"),
            CleanTarget(name: "崩溃报告",
                        url: lib.appendingPathComponent("Logs/DiagnosticReports"),
                        note: "系统崩溃报告"),
            CleanTarget(name: "废纸篓", url: home.appendingPathComponent(".Trash"),
                        note: "清空后不可恢复", isTrash: true),
        ]
        var fm = FileManager.default
        return all.filter { fm.fileExists(atPath: $0.url.path) }
    }

    /// 递归统计已分配字节；不跟随符号链接
    static func directorySize(_ url: URL) -> (bytes: Int64, count: Int) {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                      .isRegularFileKey, .isSymbolicLinkKey]
        guard let e = FileManager.default.enumerator(at: url,
                                                     includingPropertiesForKeys: keys,
                                                     options: [],
                                                     errorHandler: { _, _ in true })
        else { return (0, 0) }
        var bytes: Int64 = 0
        var count = 0
        for case let f as URL in e {
            guard let v = try? f.resourceValues(forKeys: Set(keys)) else { continue }
            if v.isSymbolicLink == true { e.skipDescendants(); continue }
            if v.isRegularFile == true {
                bytes += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                count += 1
            }
        }
        return (bytes, count)
    }

    static func scan(_ targets: [CleanTarget], progress: @escaping (CleanTarget) -> Void) -> [CleanTarget] {
        targets.map { t in
            var c = t
            let r = directorySize(t.url)
            c.bytes = r.bytes
            c.itemCount = r.count
            progress(c)
            return c
        }
    }

    /// 清理一个目标：逐个子项处理，失败不影响其它项
    static func clean(_ target: CleanTarget) -> (freed: Int64, removed: Int, failed: Int) {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(at: target.url,
                                                          includingPropertiesForKeys: nil,
                                                          options: []) else {
            return (0, 0, 1)
        }
        var freed: Int64 = 0
        var removed = 0
        var failed = 0
        for child in children {
            let size = directorySize(child).bytes
            do {
                if target.isTrash {
                    try fm.removeItem(at: child)
                } else {
                    try fm.trashItem(at: child, resultingItemURL: nil)
                }
                freed += size
                removed += 1
            } catch {
                failed += 1
            }
        }
        return (freed, removed, failed)
    }

    // MARK: - 内存

    /// 执行 purge（需要管理员授权，会弹系统密码/触控 ID）
    /// 只回收文件缓存（inactive file-backed pages），不会释放 App 已占用内存
    static func purge() -> (ok: Bool, message: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "do shell script \"/usr/sbin/purge\" with administrator privileges"]
        let pipe = Pipe()
        p.standardError = pipe
        p.standardOutput = pipe
        do {
            try p.run()
        } catch {
            return (false, "启动失败：\(error.localizedDescription)")
        }
        p.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if p.terminationStatus == 0 {
            return (true, "")
        }
        // 用户点了取消授权也会走这里
        let msg = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return (false, msg.isEmpty ? "已取消或没有权限" : msg)
    }

    // MARK: - CPU

    /// SIGTERM：让 App 自己走正常退出流程，不会丢未保存状态（不像 SIGKILL）
    static func terminate(pid: Int32) -> Bool {
        guard pid > 1, pid != getpid() else { return false }
        return kill(pid, SIGTERM) == 0
    }
}
