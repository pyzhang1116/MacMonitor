import Foundation
import SwiftUI

/// 系统盘「谁占了空间」的分布：按目录用 du 估算，口径接近 macOS 储存空间管理
struct StorageSlice: Identifiable, Hashable {
    let name: String
    var bytes: UInt64
    let color: Color
    var id: String { name }
}

enum StorageBreakdown {
    struct Group {
        let name: String
        let color: Color
        let paths: [String]
    }

    static var home: String { NSHomeDirectory() }

    /// 分类与扫描路径（-x 不跨卷；/System 跳过 /System/Volumes 以免重复计算数据卷）
    static func groups() -> [Group] {
        [
            Group(name: "应用", color: .blue, paths: ["/Applications"]),
            Group(name: "系统", color: .gray,
                  paths: ["/System/Library", "/System/Applications", "/System/DriverKit",
                          "/System/iOSSupport", "/System/Cryptexes", "/System/KernelKit",
                          "/System/x86Support"]),
            Group(name: "系统数据", color: .purple,
                  paths: ["/Library", "/usr", "/private/var", "/opt"]),
            Group(name: "应用数据", color: .orange, paths: appDataPaths()),
            Group(name: "用户文件", color: .green,
                  paths: ["Documents", "Desktop", "Downloads", "Movies", "Music",
                          "Pictures", "Public"].map { home + "/" + $0 }),
        ]
    }

    /// ~/Library 下逐个目录；跳过 Containers / Group Containers，否则 du 会触发
    /// “想访问其他 App 管理的文件”隐私弹窗
    static func appDataPaths() -> [String] {
        let lib = home + "/Library"
        let skip: Set<String> = ["Containers", "Group Containers"]
        let names = (try? FileManager.default.contentsOfDirectory(atPath: lib)) ?? []
        let paths = names.filter { !skip.contains($0) }.map { lib + "/" + $0 }
        return paths.isEmpty ? [lib] : paths
    }

    /// 五个目录组并行跑 du（本机实测合计约 20 s，主要是 /System/Library）
    static func scan() -> [StorageSlice] {
        var raw: [String: UInt64] = [:]
        let lock = NSLock()
        let group = DispatchGroup()
        for g in groups() {
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                let bytes = duBytes(g.paths)
                lock.lock(); raw[g.name] = bytes; lock.unlock()
                group.leave()
            }
        }
        group.wait()
        return groups().map { StorageSlice(name: $0.name, bytes: raw[$0.name] ?? 0, color: $0.color) }
    }

    static func duBytes(_ paths: [String]) -> UInt64 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/du")
        p.arguments = ["-sxk"] + paths
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return 0 }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        var total: UInt64 = 0
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t"),
                  let kb = UInt64(line[line.startIndex..<tab]) else { continue }
            total &+= kb &* 1024
        }
        return total
    }

    // MARK: - 缓存（避免每次启动都跑一遍 du）

    struct Cache: Codable {
        var ts: Double
        var items: [String: Double]
    }

    static var cacheURL: URL {
        let dir = URL(fileURLWithPath: home)
            .appendingPathComponent("Library/Application Support/MacMonitor", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("storage.json")
    }

    static func loadCache() -> (slices: [StorageSlice], at: Date)? {
        guard let d = try? Data(contentsOf: cacheURL),
              let c = try? JSONDecoder().decode(Cache.self, from: d) else { return nil }
        let slices = groups().compactMap { g -> StorageSlice? in
            guard let v = c.items[g.name] else { return nil }
            return StorageSlice(name: g.name, bytes: UInt64(max(0, v)), color: g.color)
        }
        guard !slices.isEmpty else { return nil }
        return (slices, Date(timeIntervalSince1970: c.ts))
    }

    static func saveCache(_ slices: [StorageSlice]) {
        var items: [String: Double] = [:]
        for s in slices where s.name != "其他" { items[s.name] = Double(s.bytes) }
        let c = Cache(ts: Date().timeIntervalSince1970, items: items)
        if let d = try? JSONEncoder().encode(c) { try? d.write(to: cacheURL) }
    }
}

// MARK: - 复用的彩条 + 图例

/// 系统盘分类彩条：各分类 + 剩余「可用」，以整盘容量为分母
struct StorageStackBar: View {
    var slices: [StorageSlice]
    var capacity: UInt64
    var height: CGFloat = 10

    var body: some View {
        let total = Double(max(capacity, 1))
        let used = slices.reduce(UInt64(0)) { $0 + $1.bytes }
        let freeShare = max(0, Double(capacity) - Double(used)) / total
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(slices) { s in
                    Rectangle()
                        .fill(s.color)
                        .frame(width: max(0, geo.size.width * CGFloat(Double(s.bytes) / total)))
                }
                Rectangle()
                    .fill(Color.primary.opacity(0.13))
                    .frame(width: max(0, geo.size.width * CGFloat(freeShare)))
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}

/// 图例：色点 + 名称 + 容量 + 占比
struct StorageLegend: View {
    var slices: [StorageSlice]
    var capacity: UInt64
    var basis: UInt64 = 0        // 占比分母：默认整盘容量，传「已用」则显示占已用比例
    var columns: Int = 2
    var font: CGFloat = 10

    private var rows: [[StorageSlice]] {
        stride(from: 0, to: slices.count, by: columns).map {
            Array(slices[$0..<min($0 + columns, slices.count)])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 10) {
                    ForEach(row) { s in
                        HStack(spacing: 4) {
                            Circle().fill(s.color).frame(width: 7, height: 7)
                            Text(s.name).foregroundStyle(.secondary)
                            Text(Format.bytes(s.bytes))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                            if (basis > 0 ? basis : capacity) > 0 {
                                Text(String(format: "%.1f%%", Double(s.bytes) / Double(basis > 0 ? basis : capacity) * 100))
                                    .monospacedDigit()
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .font(.system(size: font))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if row.count < columns {
                        ForEach(0..<(columns - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }
}
