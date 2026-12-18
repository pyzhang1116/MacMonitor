import AppKit
import SwiftUI

final class FlippedView: NSView { override var isFlipped: Bool { true } }

/// 无边框窗口默认不能成为 key window，开关/分段控件就点不动
final class KeyPanel: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var panelWindow: NSWindow?
    private var lastPanelClose = Date.distantPast
    private let model = MonitorModel()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "…"
        statusItem.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        model.onUpdate = { [weak self] in
            self?.updateTitle()
        }
        model.start()

        // 开发自检：--show-menu 时自动点开菜单，便于截屏核对配色
        if CommandLine.arguments.contains("--show-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                self?.togglePopover()
            }
        }
        if CommandLine.arguments.contains("--button-rect") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self else { return }
                var r = NSRect.zero
                if let btn = self.statusItem.button, let win = btn.window {
                    r = win.convertToScreen(btn.convert(btn.bounds, to: nil))
                }
                try? "\(r)".write(toFile: "/tmp/btnrect.txt", atomically: true, encoding: .utf8)
                NSApp.terminate(nil)
            }
        }
        if CommandLine.arguments.contains("--show-process") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self else { return }
                self.processMenu().popUp(positioning: nil, at: NSPoint(x: 1180, y: 700), in: nil)
            }
        }
    }

    // MARK: - 弹窗（左键）/ 菜单（右键）

    @objc private func statusItemClicked() {
        togglePopover()
    }

    private func showClassicMenu() {
        statusItem.menu = buildMenu()
        statusItem.button?.performClick(nil)
        DispatchQueue.main.async { [weak self] in self?.statusItem.menu = nil }
    }

    private func togglePopover() {
        // 刚因失焦收起时，别被同一次点击又打开
        if Date().timeIntervalSince(lastPanelClose) < 0.35 { return }
        if let w = panelWindow, w.isVisible {
            panelWindow = nil
            w.orderOut(nil)
            return
        }
        let width: CGFloat = 470
        let height: CGFloat = 780
        // 内容高度 → 同步 documentView 高度；否则收起卡片后高度不变，会出现串联/重影
        final class Sizer { var apply: ((CGFloat) -> Void)? }
        let sizer = Sizer()
        let root = DetailView(
            model: model,
            compact: true,
            onCopy: { [weak self] in self?.copySnapshot() },
            onOpenWindow: { [weak self] in
                self?.closePanel()
                self?.openDetail()
            },
            onHeight: { h in sizer.apply?(h) }
        )
        let effect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true

        let hostView = NSHostingView(rootView: root)
        hostView.frame = NSRect(x: 0, y: 0, width: width, height: 10)
        let contentHeight = max(hostView.fittingSize.height, height)
        hostView.frame = NSRect(x: 0, y: 0, width: width, height: contentHeight)

        let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: contentHeight))
        doc.addSubview(hostView)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .allowed
        scroll.documentView = doc
        scroll.wantsLayer = true
        scroll.layer?.masksToBounds = true
        scroll.contentView.wantsLayer = true
        scroll.contentView.layer?.masksToBounds = true
        scroll.contentView.scroll(to: .zero)
        scroll.autoresizingMask = [.width, .height]
        effect.addSubview(scroll)

        // 内容高度变化时同步 doc 高度，并保持滚动位置（否则收起卡片后画面会乱跳/串位）
        sizer.apply = { h in
            let newH = max(h, 10)
            guard abs(doc.frame.height - newH) > 0.5 else { return }
            let clip = scroll.contentView
            let oldY = clip.bounds.origin.y
            NSAnimationContext.beginGrouping()
            NSAnimationContext.current.duration = 0
            hostView.frame = NSRect(x: 0, y: 0, width: width, height: newH)
            doc.frame = NSRect(x: 0, y: 0, width: width, height: newH)
            let maxY = max(0, newH - clip.bounds.height)
            clip.scroll(to: NSPoint(x: 0, y: min(max(oldY, 0), maxY)))
            scroll.reflectScrolledClipView(clip)
            NSAnimationContext.endGrouping()
        }

        let w = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                         styleMask: [.borderless],
                         backing: .buffered,
                         defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        w.level = .popUpMenu
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .transient]
        w.contentView = effect
        w.delegate = self
        w.isMovable = false

        guard let button = statusItem.button, let bwin = button.window else { return }
        let btnRect = bwin.convertToScreen(button.convert(button.bounds, to: nil))
        var x = btnRect.midX - width / 2
        x = min(max(x, 8), (NSScreen.main?.frame.width ?? 1920) - width - 8)
        let y = max(btnRect.minY - height - 6, 8)
        w.setFrameOrigin(NSPoint(x: x, y: y))

        if ProcessInfo.processInfo.environment["MMDEBUG"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                let clip = scroll.contentView
                let txt = """
                window=\(w.frame)
                effect=\(effect.frame)
                scroll=\(scroll.frame) clipBounds=\(clip.bounds) doc=\(doc.frame)
                host=\(hostView.frame) flipped=\(hostView.isFlipped)
                contentH=\(contentHeight) scrollH=\(scroll.frame.height)
                """
                try? txt.write(toFile: "/tmp/panelframes.txt", atomically: true, encoding: .utf8)
            }
        }
        panelWindow = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeKey()
    }

    private func closePanel() {
        panelWindow?.orderOut(nil)
        panelWindow = nil
        lastPanelClose = Date()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard (notification.object as? NSWindow) === panelWindow else { return }
        // 点了详细窗口/别的 App 就收起，和 popover 行为一致
        closePanel()
    }

    // MARK: - 菜单栏标题（按负载着色）

    private func updateTitle() {
        guard let s = model.sample else { statusItem.button?.title = "…"; return }

        var text = s.cpuTemp > 0
            ? String(format: "%.0f%%  %.0f°", s.cpu, s.cpuTemp)
            : String(format: "%.0f%%", s.cpu)
        if let kb = model.keyboard, let p = kb.percent, p <= 20 {
            text += "  ⌨\(p)%"
        }

        let color: NSColor
        switch max(s.cpu, s.cpuTemp) {
        case ..<50: color = .systemGreen
        case ..<75: color = .systemOrange
        default: color = .systemRed
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: color
        ]
        statusItem.button?.attributedTitle = NSAttributedString(string: text, attributes: attrs)
    }

    // MARK: - 菜单

    @discardableResult
    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        let s = model.sample

        _ = s

        menu.addItem(.separator())

        if let s {
            if !model.disks.isEmpty {
                menu.addItem(.separator())
                for d in model.disks {
                    let tag = d.isInternal ? "内置" : "外置"
                    add(menu, "\(tag)  \(d.name)   \(Format.temp(d.temp ?? 0))",
                        color: tempColor(d.temp ?? 0))
                }
            }

            menu.addItem(.separator())
            if model.devices.isEmpty {
                add(menu, "未检测到带电池的蓝牙设备")
            } else {
                for d in model.devices.sorted(by: { ($0.percent ?? 0) < ($1.percent ?? 0) }) {
                    let p = d.percent.map { "\($0)%" } ?? "--"
                    let item = NSMenuItem(title: "\(d.name)  \(p)", action: #selector(noop), keyEquivalent: "")
                    item.target = self
                    item.isEnabled = true
                    item.attributedTitle = NSAttributedString(string: "\(d.name)  \(p)", attributes: [
                        .foregroundColor: NSColor.labelColor,
                        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                    ])
                    item.image = NSImage(systemSymbolName: HIDReader.sfSymbol(d.category),
                                         accessibilityDescription: d.category)
                    menu.addItem(item)
                }
            }

            if !model.topCPU.isEmpty || !model.topMem.isEmpty {
                menu.addItem(.separator())
                let procItem = NSMenuItem(title: "占用最高的进程", action: nil, keyEquivalent: "")
                procItem.submenu = processMenu()
                menu.addItem(procItem)
            }
        } else {
            add(menu, "采集等待中…")
        }

        menu.addItem(.separator())

        let detail = NSMenuItem(title: "单独的详细窗口…", action: #selector(openDetail), keyEquivalent: "i")
        detail.target = self
        menu.addItem(detail)

        let copy = NSMenuItem(title: "复制当前快照", action: #selector(copySnapshot), keyEquivalent: "c")
        copy.target = self
        menu.addItem(copy)

        let intervalMenu = NSMenu()
        for sec in [2.0, 3.0, 5.0, 10.0] {
            let item = NSMenuItem(title: "\(Int(sec)) 秒", action: #selector(setInterval(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = sec
            item.state = (abs(model.interval - sec) < 0.01) ? .on : .off
            intervalMenu.addItem(item)
        }
        let intervalItem = NSMenuItem(title: "采样间隔", action: nil, keyEquivalent: "")
        intervalItem.submenu = intervalMenu
        menu.addItem(intervalItem)

        let monMenu = NSMenu()
        let monOn = NSMenuItem(title: "计入显示器功耗", action: #selector(toggleMonitor), keyEquivalent: "")
        monOn.target = self
        monOn.state = model.monitorEnabled ? .on : .off
        monMenu.addItem(monOn)
        monMenu.addItem(.separator())
        let monHead = NSMenuItem(title: String(format: "%@ · 能效 %.1f cd/W", DisplayPower.model,
                                               DisplayPower.energyEfficiency), action: nil, keyEquivalent: "")
        monHead.isEnabled = false
        monMenu.addItem(monHead)
        for w in DisplayPower.presets {
            let it = NSMenuItem(title: String(format: "%.0f W", w),
                                action: #selector(setMonitorWatts(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = w
            it.state = abs(model.monitorWatts - w) < 0.01 ? .on : .off
            monMenu.addItem(it)
        }
        let monItem = NSMenuItem(title: "显示器功耗", action: nil, keyEquivalent: "")
        monItem.submenu = monMenu
        menu.addItem(monItem)

        let login = NSMenuItem(title: "开机自动启动", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)

        if !HelperInstaller.ready {
            let power = NSMenuItem(title: "启用功耗采集（需管理员）",
                                   action: #selector(installPower), keyEquivalent: "")
            power.target = self
            menu.addItem(power)
        }

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 MacMonitor", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    private func processMenu() -> NSMenu {
        let menu = NSMenu()
        let head = NSMenuItem(title: "CPU", action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        for p in model.topCPU {
            add(menu, "  \(shortName(p.name))   \(String(format: "%.0f%%", p.cpu))",
                color: loadColor(p.cpu), size: 11)
        }
        menu.addItem(.separator())
        let head2 = NSMenuItem(title: "内存", action: nil, keyEquivalent: "")
        head2.isEnabled = false
        menu.addItem(head2)
        for p in model.topMem {
            add(menu, "  \(shortName(p.name))   \(Format.bytes(p.memBytes))",
                color: .secondaryLabelColor, size: 11)
        }
        return menu
    }

    @objc private func noop() {}

    @objc private func toggleMonitor() {
        model.setMonitorEnabled(!model.monitorEnabled)
        buildMenu()
    }

    @objc private func setMonitorWatts(_ sender: NSMenuItem) {
        if let w = sender.representedObject as? Double { model.setMonitorWatts(w) }
        buildMenu()
    }

    /// 一行内多段配色（内存细分用）
    private func addRich(_ menu: NSMenu, _ parts: [(String, NSColor)]) {
        let title = parts.map { $0.0 }.joined()
        let item = NSMenuItem(title: title, action: #selector(noop), keyEquivalent: "")
        item.target = self
        item.isEnabled = true
        let str = NSMutableAttributedString(string: "")
        for (text, color) in parts {
            str.append(NSAttributedString(string: text, attributes: [
                .foregroundColor: color,
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            ]))
        }
        item.attributedTitle = str
        menu.addItem(item)
    }

    private func shortName(_ name: String) -> String {
        name.count > 24 ? String(name.prefix(24)) + "…" : name
    }

    private func add(_ menu: NSMenu, _ title: String, color: NSColor? = nil, size: CGFloat = 12) {
        // 用 noop action 保持 isEnabled = true：否则 AppKit 会把条目置灰，彩色字会被压暗
        let item = NSMenuItem(title: title, action: #selector(noop), keyEquivalent: "")
        item.target = self
        item.isEnabled = true
        if let color {
            item.attributedTitle = NSAttributedString(string: title, attributes: [
                .foregroundColor: color,
                .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
            ])
        }
        menu.addItem(item)
    }

    // MARK: - 颜色

    private func loadColor(_ v: Double) -> NSColor {
        switch v {
        case ..<35: return .systemGreen
        case ..<70: return .systemOrange
        default: return .systemRed
        }
    }

    private func usageColor(_ v: Double) -> NSColor {
        switch v {
        case ..<70: return .systemGreen
        case ..<85: return .systemOrange
        default: return .systemRed
        }
    }

    private func tempColor(_ v: Double) -> NSColor {
        switch v {
        case 0: return .secondaryLabelColor
        case ..<55: return .systemGreen
        case ..<75: return .systemOrange
        default: return .systemRed
        }
    }

    // MARK: - 动作

    @objc private func openDetail() {
        if window == nil {
            let host = NSHostingController(rootView: DetailView(model: model))
            let w = NSWindow(contentViewController: host)
            w.title = "Mac 状态监控"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 540, height: 900))
            w.center()
            w.isReleasedWhenClosed = false
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func copySnapshot() {
        guard let s = model.sample else { return }
        var lines: [String] = []
        lines.append(String(format: "CPU %.1f%%  %.1f°C", s.cpu, s.cpuTemp))
        let m = model.memory
        lines.append(String(format: "内存 %@ / %@ (%.0f%%)：应用 %@ · 联动 %@ · 压缩 %@ · 缓存 %@ · 空闲 %@",
                            Format.bytes(m.used), Format.bytes(m.total), m.usedPercent,
                            Format.bytes(m.app), Format.bytes(m.wired), Format.bytes(m.compressed),
                            Format.bytes(m.cached), Format.bytes(m.free)))
        for d in model.disks {
            lines.append("\(d.isInternal ? "内置" : "外置") \(d.name): \(Format.temp(d.temp ?? 0))")
        }
        for d in model.devices {
            lines.append("\(d.name): \(d.percent.map { "\($0)%" } ?? "--")")
        }
        if !model.topCPU.isEmpty {
            lines.append("CPU Top: " + model.topCPU.map { "\($0.name) \(String(format: "%.0f%%", $0.cpu))" }.joined(separator: ", "))
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(lines.joined(separator: "\n"), forType: .string)
    }

    @objc private func setInterval(_ sender: NSMenuItem) {
        guard let sec = sender.representedObject as? TimeInterval else { return }
        model.start(interval: sec)
    }

    @objc private func toggleLogin() {
        if LoginItem.isEnabled {
            LoginItem.disable()
        } else {
            _ = LoginItem.enable()
        }
        buildMenu()
    }

    @objc private func installPower() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = HelperInstaller.install()
            DispatchQueue.main.async {
                self.model.tick()
                self.buildMenu()
            }
        }
    }

    @objc private func quit() {
        model.stop()
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

}
