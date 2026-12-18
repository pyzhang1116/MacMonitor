import Foundation

/// 历史采样落盘：沿用旧版 ~/Library/Application Support/MacMonitor/history-YYYY-MM-DD.jsonl
final class HistoryLogger: @unchecked Sendable {
    private let baseDir: URL
    private let fm = FileManager.default

    init() {
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        baseDir = support.appendingPathComponent("MacMonitor", isDirectory: true)
        try? fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
    }

    private func fileURL() -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return baseDir.appendingPathComponent("history-\(f.string(from: Date())).jsonl")
    }

    func append(_ sample: MetricSample) {
        let url = fileURL()
        guard let data = try? JSONEncoder().encode(sample),
              let line = String(data: data, encoding: .utf8) else { return }
        let record = line + "\n"
        if fm.fileExists(atPath: url.path), let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            if let d = record.data(using: .utf8) { handle.write(d) }
            try? handle.close()
        } else {
            try? record.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// 当天主机累计耗电（Wh）+ 有采样的时长（秒）：对相邻采样做功率积分，间隔异常（睡眠/关机）跳过
    func energyToday() -> (wh: Double, awake: Double) {
        let rows = load(limit: 200_000)
        guard rows.count > 1 else { return (0, 0) }
        var wh = 0.0
        var awake = 0.0
        for i in 1..<rows.count {
            let dt = rows[i].ts - rows[i - 1].ts
            guard dt > 0, dt < 120 else { continue }
            awake += dt
            let w = wallWatts(rows[i])
            wh += w * dt / 3600
        }
        if let last = rows.last {
            let dt = min(max(Date().timeIntervalSince1970 - last.ts, 0), 120)
            awake += dt
            let w = wallWatts(last)
            wh += w * dt / 3600
        }
        return (wh, awake)
    }

    /// 整机功率：优先用记录里的 wallPower，旧记录按同一口径从组件功耗推算
    private func wallWatts(_ s: MetricSample) -> Double {
        if s.wallPower > 0 { return s.wallPower }
        return PowerReader.PowerBreakdown.estimateWall(componentTotal: max(s.power, 0))
    }

    func load(limit: Int = 600) -> [MetricSample] {
        guard let text = try? String(contentsOf: fileURL(), encoding: .utf8) else { return [] }
        var rows: [MetricSample] = []
        for line in text.split(separator: "\n") {
            guard let d = line.data(using: .utf8),
                  let s = try? JSONDecoder().decode(MetricSample.self, from: d) else { continue }
            rows.append(s)
        }
        if rows.count > limit { rows = Array(rows.suffix(limit)) }
        return rows
    }
}
