import Darwin
import Foundation

/// 顺序读写测速：写一个临时大文件再读回来，用 F_NOCACHE 绕过统一缓存
/// 只写系统临时目录，测完立刻删除；1 GB 对 SSD 的磨损可以忽略（约 0.0002% 的每日写入量级）
enum DiskSpeed {
    struct Result: Sendable {
        var writeMBs: Double = 0
        var readMBs: Double = 0
        var sizeMB: Int = 0
        var error: String = ""

        var ok: Bool { error.isEmpty && writeMBs > 0 && readMBs > 0 }
    }

    static func run(sizeMB: Int = 1024, dir: URL? = nil) -> Result {
        var r = Result(sizeMB: sizeMB)
        let base = dir ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let url = base.appendingPathComponent("macmonitor-speedtest.bin")
        defer { unlink(url.path) }

        let chunk = 4 * 1024 * 1024
        var buf = [UInt8](repeating: 0, count: chunk)
        for i in 0..<chunk { buf[i] = UInt8(truncatingIfNeeded: i &* 2654435761 >> 13) }

        let total = sizeMB * 1024 * 1024

        // 顺序写
        let wfd = open(url.path, O_CREAT | O_TRUNC | O_WRONLY, 0o600)
        guard wfd >= 0 else {
            r.error = "无法创建测试文件：" + String(cString: strerror(errno))
            return r
        }
        _ = fcntl(wfd, F_NOCACHE, 1)
        let w0 = DispatchTime.now().uptimeNanoseconds
        var written = 0
        while written < total {
            let n = buf.withUnsafeBytes { write(wfd, $0.baseAddress, chunk) }
            if n <= 0 { break }
            written += n
        }
        fsync(wfd)
        close(wfd)
        let wSec = Double(DispatchTime.now().uptimeNanoseconds - w0) / 1_000_000_000
        guard written > 0, wSec > 0 else {
            r.error = "写入失败（磁盘可能已满或只读）"
            return r
        }
        r.writeMBs = Double(written) / 1_048_576 / wSec

        // 顺序读
        let rfd = open(url.path, O_RDONLY)
        guard rfd >= 0 else {
            r.error = "无法重新打开测试文件"
            return r
        }
        _ = fcntl(rfd, F_NOCACHE, 1)
        let r0 = DispatchTime.now().uptimeNanoseconds
        var got: Int64 = 0
        while true {
            let n = buf.withUnsafeMutableBytes { read(rfd, $0.baseAddress, chunk) }
            if n <= 0 { break }
            got += Int64(n)
        }
        close(rfd)
        let rSec = Double(DispatchTime.now().uptimeNanoseconds - r0) / 1_000_000_000
        if got > 0, rSec > 0 {
            r.readMBs = Double(got) / 1_048_576 / rSec
        }
        return r
    }
}
