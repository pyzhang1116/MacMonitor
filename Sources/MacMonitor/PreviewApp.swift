import AppKit
import SwiftUI

/// 仅用于开发自检：直接打开详情窗口（命令行参数 --preview）
@MainActor
final class PreviewDelegate: NSObject, NSApplicationDelegate {
    private let model = MonitorModel()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let host = NSHostingController(rootView: DetailView(model: model))
        let w = NSWindow(contentViewController: host)
        w.title = "Mac 状态监控"
        w.styleMask = [.titled, .closable, .resizable]
        w.setContentSize(NSSize(width: 540, height: 980))
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
        model.start(interval: 1.5)

        // --snapshot-panel <路径>：只渲染菜单栏面板那份内容（470 pt 宽）
        if let idx = CommandLine.arguments.firstIndex(of: "--snapshot-panel"),
           idx + 1 < CommandLine.arguments.count {
            let path = CommandLine.arguments[idx + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                let host = NSHostingView(rootView:
                    DetailView(model: self.model, compact: true)
                        .frame(width: 470)
                        .background(Color(nsColor: .windowBackgroundColor)))
                host.frame = NSRect(x: 0, y: 0, width: 470, height: 3120)
                host.layoutSubtreeIfNeeded()
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    if let data = rep.representation(using: .png, properties: [:]) {
                        try? data.write(to: URL(fileURLWithPath: path))
                        print("panel snapshot written: \(path)")
                    }
                }
                NSApp.terminate(nil)
            }
        }
        // --snapshot <路径>：窗口内容自渲染成 PNG，方便自动化自检
        if let idx = CommandLine.arguments.firstIndex(of: "--snapshot"),
           idx + 1 < CommandLine.arguments.count {
            let path = CommandLine.arguments[idx + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                // 离屏渲染整页（比窗口更高），避免长页面被裁掉
                let host = NSHostingView(rootView: DetailView(model: self.model))
                host.frame = NSRect(x: 0, y: 0, width: 540, height: 2940)
                host.layoutSubtreeIfNeeded()
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    if let data = rep.representation(using: .png, properties: [:]) {
                        try? data.write(to: URL(fileURLWithPath: path))
                        print("snapshot written: \(path)")
                    }
                }
                NSApp.terminate(nil)
            }
        }
    }
}
