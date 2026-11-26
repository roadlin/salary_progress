import AppKit
import SwiftUI
import Combine
import Carbon

/// 支持拖动、双击、右键菜单和悬停检测的 HostingView
final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    var onDoubleClick: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var contextMenuProvider: (() -> NSMenu)?
    private var hoverArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let a = NSTrackingArea(rect: .zero,
                               options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(a)
        hoverArea = a
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if event.trackingArea === hoverArea { onHover?(true) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if event.trackingArea === hoverArea { onHover?(false) }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
        } else {
            window?.performDrag(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = contextMenuProvider?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}

/// 菜单栏迷你进度条（模板图，自动适配深色 / 浅色菜单栏）
enum MenuBarIcon {
    static func bar(progress: Double, working: Bool, beat: Bool) -> NSImage {
        let w: CGFloat = 30, h: CGFloat = 16, bh: CGFloat = 6
        let img = NSImage(size: NSSize(width: w + 6, height: h), flipped: false) { _ in
            let y = (h - bh) / 2
            NSColor.black.withAlphaComponent(0.3).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: y, width: w, height: bh), xRadius: bh / 2, yRadius: bh / 2).fill()
            let p = CGFloat(min(max(progress, 0), 1))
            if p > 0 {
                NSColor.black.setFill()
                NSBezierPath(roundedRect: NSRect(x: 0, y: y, width: max(bh, w * p), height: bh),
                             xRadius: bh / 2, yRadius: bh / 2).fill()
            }
            if working {
                // 每秒明暗交替的小圆点：不含数字也能感受到“按秒在赚”
                NSColor.black.withAlphaComponent(beat ? 1 : 0.25).setFill()
                NSBezierPath(ovalIn: NSRect(x: w + 2.5, y: h / 2 - 1.75, width: 3.5, height: 3.5)).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }

    static let plain: NSImage = {
        let img = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "工作进度") ?? NSImage()
        img.isTemplate = true
        return img
    }()
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = SalaryStore.shared
    let ticker = Ticker()
    let privacy = PrivacyState()
    /// 菜单栏详情面板使用独立的隐私状态（临时查看互不影响）
    let popoverPrivacy = PrivacyState()
    var panel: NSPanel!
    var hosting: DraggableHostingView<AnyView>!
    var statusItem: NSStatusItem!
    /// 菜单栏下拉详情面板（自绘，精确贴在图标正下方）
    var dropdown: NSPanel!
    var dropdownHosting: NSHostingView<AnyView>!
    var outsideClickMonitor: Any?
    var settingsWindow: NSWindow?
    var hotKey: HotKey?
    var revealTimer: Timer?
    var popoverRevealTimer: Timer?
    var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupPanel()
        setupStatusItem()
        setupDropdown()

        store.$compact.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.fitPanel() }
        }.store(in: &bag)
        store.$opacity.sink { [weak self] v in self?.panel.alphaValue = v }.store(in: &bag)
        store.$hideFromCapture.sink { [weak self] v in self?.applyCaptureProtection(v) }.store(in: &bag)
        ticker.$now.sink { [weak self] _ in
            self?.updateStatusItem()
            DispatchQueue.main.async {
                self?.fitPanelIfNeeded()
                self?.positionDropdown()
            }
        }.store(in: &bag)
        store.objectWillChange.merge(with: privacy.objectWillChange).sink { [weak self] in
            DispatchQueue.main.async {
                self?.refreshAutoPrivacy()
                self?.applyPanelVisibility()
                self?.updateStatusItem()
            }
        }.store(in: &bag)

        // 显示器变化（插拔、开启镜像 / 投屏）时重新判断
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.refreshAutoPrivacy()
        }
        refreshAutoPrivacy()
        applyPanelVisibility()

        // 老板键 ⌃⌥H
        hotKey = HotKey(keyCode: kVK_ANSI_H, modifiers: controlKey | optionKey) { [weak self] in
            self?.bossKey()
        }

        if !store.configured {
            store.configured = true
            openSettings()
        }
    }

    // MARK: 隐私

    private func refreshAutoPrivacy() {
        let s = DisplayDetector.state()
        let triggered = (store.autoPrivacyMirroring && s.mirrored) || (store.autoPrivacyExternal && s.external)
        if privacy.autoTriggered != triggered { privacy.autoTriggered = triggered }
        if popoverPrivacy.autoTriggered != triggered { popoverPrivacy.autoTriggered = triggered }
    }

    /// on = 截图 / 录屏 / 共享屏幕时隐藏；off = 正常出现在截图里
    private func applyCaptureProtection(_ on: Bool) {
        let type: NSWindow.SharingType = on ? .none : .readOnly
        for w in [panel, settingsWindow, dropdown].compactMap({ $0 }) {
            w.sharingType = type
            if w.isVisible { w.orderFrontRegardless() }   // 让窗口服务器立即应用新设置
        }
    }

    private func shouldReveal(hovering: Bool) -> Bool {
        switch store.revealMode {
        case 1: return hovering && NSEvent.modifierFlags.contains(.option)
        case 2: return hovering
        default: return false
        }
    }

    private func handleHover(_ inside: Bool) {
        privacy.hovering = inside
        revealTimer?.invalidate()
        revealTimer = nil
        if inside {
            // 悬停期间以 10Hz 检查 ⌥ 是否按下（读取当前修饰键状态，不需要任何权限）
            let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.updateReveal() }
            RunLoop.main.add(t, forMode: .common)
            revealTimer = t
        }
        updateReveal()
    }

    private func updateReveal() {
        let should = shouldReveal(hovering: privacy.hovering)
        if privacy.revealed != should { privacy.revealed = should }
    }

    @objc func bossKey() {
        privacy.panic.toggle()
        if privacy.panic { hideDropdown() }
        applyPanelVisibility()
        updateStatusItem()
    }

    // MARK: 悬浮窗

    private func setupPanel() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 200),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.sharingType = store.hideFromCapture ? .none : .readOnly

        let h = DraggableHostingView(rootView: AnyView(FloatingView(store: store, ticker: ticker, privacy: privacy)))
        h.onDoubleClick = { [weak self] in self?.store.compact.toggle() }
        h.onHover = { [weak self] inside in self?.handleHover(inside) }
        h.contextMenuProvider = { [weak self] in self?.buildMenu() ?? NSMenu() }
        hosting = h
        p.contentView = h
        panel = p

        if p.setFrameUsingName("SalaryPanel") {
            fitPanel()
        } else {
            p.setContentSize(h.fittingSize)
            moveToDefaultPosition()
        }
        p.setFrameAutosaveName("SalaryPanel")
        p.alphaValue = store.opacity
    }

    private func applyPanelVisibility() {
        let shouldShow = store.showPanel && !privacy.panic
        if shouldShow && !panel.isVisible {
            panel.orderFrontRegardless()
        } else if !shouldShow && panel.isVisible {
            panel.orderOut(nil)
            handleHover(false)
        }
    }

    /// 内容高度变化（如出现“今天提前下班”提示）时自动适配
    private func fitPanelIfNeeded() {
        guard panel.isVisible else { return }
        let size = hosting.fittingSize
        let current = panel.contentLayoutRect.size
        if abs(size.height - current.height) > 0.5 || abs(size.width - current.width) > 0.5 { fitPanel() }
    }

    /// 按内容调整大小，保持左上角不动
    func fitPanel() {
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        var f = panel.frame
        let top = f.maxY
        f.size = size
        f.origin.y = top - size.height
        panel.setFrame(f, display: true)
        panel.invalidateShadow()
    }

    @objc func moveToDefaultPosition() {
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let s = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: vf.maxX - s.width - 20, y: vf.maxY - s.height - 20))
        store.showPanel = true
        privacy.panic = false
        applyPanelVisibility()
    }

    // MARK: 菜单栏

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "SalaryProgressStatusItem"
        if let b = statusItem.button {
            b.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            b.target = self
            b.action = #selector(statusItemClicked(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateStatusItem()
    }

    private func setupDropdown() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 220),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.sharingType = store.hideFromCapture ? .none : .readOnly
        let h = NSHostingView(rootView: AnyView(PopoverView(store: store, ticker: ticker, privacy: popoverPrivacy)))
        p.contentView = h
        dropdownHosting = h
        dropdown = p
    }

    private func menuBarText(_ snap: Snapshot) -> String {
        guard let mode = privacy.menuBarMode(store) else { return "" }
        if store.menuBarText == 1 {
            if !snap.configValid { return "配置有误" }
            switch snap.status {
            case .working: return "下班 " + Fmt.hms(snap.secondsToNext)
            case .lunch:   return "午休 " + Fmt.hms(snap.secondsToNext)
            case .before:  return "上班 " + Fmt.hms(snap.secondsToNext)
            case .after:   return "已下班"
            case .dayOff:  return "休息日"
            }
        }
        switch mode {
        case .plain:   return Fmt.money(snap.todayEarned, store.currency, store.decimals)
        case .percent: return Fmt.percent(snap.todayProgress, 3)
        case .blur, .hidden: return ""
        }
    }

    private func updateStatusItem() {
        guard let b = statusItem?.button else { return }
        let snap = Calculator.compute(store, now: ticker.now)
        let working = snap.status == .working
        let beat = Int(ticker.now.timeIntervalSince1970) % 2 == 0

        var image: NSImage? = nil
        var text = ""
        if privacy.panic {
            image = MenuBarIcon.plain           // 老板键：只留一个普通图标
        } else {
            switch store.menuBarStyle {
            case 0:
                image = MenuBarIcon.bar(progress: snap.todayProgress, working: working, beat: beat)
                text = menuBarText(snap)
            case 1:
                text = menuBarText(snap)
                if text.isEmpty { image = MenuBarIcon.bar(progress: snap.todayProgress, working: working, beat: beat) }
            case 2:
                image = MenuBarIcon.bar(progress: snap.todayProgress, working: working, beat: beat)
            default:
                image = MenuBarIcon.plain
            }
        }
        b.image = image
        b.title = text.isEmpty ? "" : (image == nil ? text : " " + text)
        b.imagePosition = text.isEmpty ? .imageOnly : .imageLeading
    }

    @objc func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            hideDropdown()
            statusItem.menu = buildMenu()
            sender.performClick(nil)
            statusItem.menu = nil
        } else if dropdown.isVisible {
            hideDropdown()
        } else {
            showDropdown()
        }
    }

    // MARK: 菜单栏下拉面板

    private func showDropdown() {
        positionDropdown(force: true)
        dropdown.orderFrontRegardless()
        statusItem.button?.highlight(true)

        // 点击面板以外的任何地方自动收起（鼠标事件监听无需辅助功能权限）
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hideDropdown()
        }

        popoverPrivacy.hovering = true
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.updatePopoverReveal() }
        RunLoop.main.add(t, forMode: .common)
        popoverRevealTimer = t
        updatePopoverReveal()
    }

    func hideDropdown() {
        guard dropdown != nil, dropdown.isVisible else { return }
        dropdown.orderOut(nil)
        statusItem.button?.highlight(false)
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m) }
        outsideClickMonitor = nil
        popoverRevealTimer?.invalidate()
        popoverRevealTimer = nil
        popoverPrivacy.hovering = false
        popoverPrivacy.revealed = false
    }

    /// 先测量内容尺寸，再贴着菜单栏图标正下方摆放（水平居中于图标，并限制在屏幕内）
    func positionDropdown(force: Bool = false) {
        guard let dropdown, force || dropdown.isVisible,
              let button = statusItem.button, let bw = button.window else { return }
        dropdownHosting.layoutSubtreeIfNeeded()
        let size = dropdownHosting.fittingSize
        let anchor = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = bw.screen ?? NSScreen.main
        let vf = screen?.visibleFrame ?? anchor
        let x = min(max(anchor.midX - size.width / 2, vf.minX + 6), vf.maxX - size.width - 6)
        let y = anchor.minY - 6 - size.height
        let frame = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        if dropdown.frame != frame {
            dropdown.setFrame(frame, display: true)
            dropdown.invalidateShadow()
        }
    }

    private func updatePopoverReveal() {
        let should = shouldReveal(hovering: popoverPrivacy.hovering)
        if popoverPrivacy.revealed != should { popoverPrivacy.revealed = should }
    }

    // MARK: 菜单

    func buildMenu() -> NSMenu {
        let m = NSMenu()
        m.delegate = self
        m.addItem(withTitle: "显示桌面悬浮窗", action: #selector(togglePanel), keyEquivalent: "").tag = 1
        m.addItem(withTitle: "紧凑模式", action: #selector(toggleCompact), keyEquivalent: "").tag = 2
        m.addItem(withTitle: "重置悬浮窗位置", action: #selector(moveToDefaultPosition), keyEquivalent: "")
        m.addItem(withTitle: "老板键隐藏（⌃⌥H）", action: #selector(bossKey), keyEquivalent: "").tag = 3
        m.addItem(withTitle: "截图 / 录屏时隐藏窗口", action: #selector(toggleHideFromCapture), keyEquivalent: "").tag = 5
        m.addItem(.separator())
        let header = m.addItem(withTitle: "显示方式", action: nil, keyEquivalent: "")
        header.isEnabled = false
        for mode in PrivacyMode.allCases {
            let item = m.addItem(withTitle: "    " + mode.title, action: #selector(selectPrivacyMode(_:)), keyEquivalent: "")
            item.tag = 100 + mode.rawValue
        }
        let header2 = m.addItem(withTitle: "菜单栏", action: nil, keyEquivalent: "")
        header2.isEnabled = false
        for (i, title) in ["进度条 + 文字", "仅文字", "仅进度条", "仅图标"].enumerated() {
            let item = m.addItem(withTitle: "    " + title, action: #selector(selectMenuBarStyle(_:)), keyEquivalent: "")
            item.tag = 200 + i
        }
        let cd = m.addItem(withTitle: "    文字显示下班倒计时", action: #selector(toggleCountdownText), keyEquivalent: "")
        cd.tag = 4
        m.addItem(.separator())
        m.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        m.addItem(.separator())
        m.addItem(withTitle: "退出", action: #selector(quit), keyEquivalent: "q")
        m.items.forEach { if $0.action != nil { $0.target = self } }
        return m
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.item(withTag: 1)?.state = store.showPanel ? .on : .off
        menu.item(withTag: 2)?.state = store.compact ? .on : .off
        menu.item(withTag: 3)?.state = privacy.panic ? .on : .off
        menu.item(withTag: 4)?.state = store.menuBarText == 1 ? .on : .off
        menu.item(withTag: 5)?.state = store.hideFromCapture ? .on : .off
        for mode in PrivacyMode.allCases {
            menu.item(withTag: 100 + mode.rawValue)?.state = store.privacyMode == mode.rawValue ? .on : .off
        }
        for i in 0..<4 {
            menu.item(withTag: 200 + i)?.state = store.menuBarStyle == i ? .on : .off
        }
    }

    @objc func selectPrivacyMode(_ sender: NSMenuItem) { store.privacyMode = sender.tag - 100 }
    @objc func selectMenuBarStyle(_ sender: NSMenuItem) { store.menuBarStyle = sender.tag - 200 }
    @objc func toggleCountdownText() { store.menuBarText = store.menuBarText == 1 ? 0 : 1 }
    @objc func toggleHideFromCapture() { store.hideFromCapture.toggle() }

    @objc func togglePanel() {
        store.showPanel.toggle()
        if store.showPanel { privacy.panic = false }
    }

    @objc func toggleCompact() { store.compact.toggle() }

    @objc func openSettings() {
        hideDropdown()
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 720),
                             styleMask: [.titled, .closable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "工作进度 · 设置"
            w.contentViewController = NSHostingController(rootView: SettingsView(store: store))
            w.isReleasedWhenClosed = false
            w.sharingType = store.hideFromCapture ? .none : .readOnly
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
