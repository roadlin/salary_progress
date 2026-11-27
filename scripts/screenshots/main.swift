// 用演示数据离屏渲染 README 截图：不读取、不修改你的真实配置
// 用法：./scripts/screenshots.sh
import AppKit
import SwiftUI

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/screenshots")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
PanelBackground.snapshotMode = true

// MARK: - 演示数据

let store = SalaryStore.shared
store.monthlySalary = 20000
store.currency = "¥"
store.dayMode = 0
store.workdays = [2, 3, 4, 5, 6]
store.startMinutes = 9 * 60 + 30
store.endMinutes = 18 * 60 + 30
store.lunchEnabled = true
store.lunchStartMinutes = 12 * 60
store.lunchEndMinutes = 13 * 60 + 30
store.decimals = 3
store.privacyMode = PrivacyMode.percent.rawValue
store.revealMode = 1
store.autoPrivacyMirroring = true
store.autoPrivacyExternal = false
store.hideFromCapture = true
store.menuBarStyle = 0
store.menuBarText = 0
store.weekdayEndOverrides = ["6": 17 * 60 + 30]
store.dateEndOverrides = [:]
store.autoCheckUpdates = true

/// 固定一个周三下午，保证每次生成的截图一致
let demoNow: Date = {
    var c = DateComponents()
    c.year = 2026; c.month = 11; c.day = 18; c.hour = 15; c.minute = 21; c.second = 36
    return Calendar.current.date(from: c)!
}()
let snap = Calculator.compute(store, now: demoNow)
let privacy = PrivacyState()

// MARK: - 渲染工具

let scale: CGFloat = 2

/// 把 SwiftUI 视图放进离屏窗口，按 2x 渲染成位图
func render<V: View>(_ view: V, appearance: NSAppearance.Name = .darkAqua) -> NSImage {
    let host = NSHostingView(rootView: view)
    let size = host.fittingSize
    host.frame = CGRect(origin: .zero, size: size)
    let win = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: size.width, height: size.height),
                       styleMask: .borderless, backing: .buffered, defer: false)
    win.isOpaque = false
    win.backgroundColor = .clear
    win.appearance = NSAppearance(named: appearance)
    win.contentView = host
    win.orderFrontRegardless()
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.6))

    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    host.cacheDisplay(in: host.bounds, to: rep)
    win.orderOut(nil)
    let img = NSImage(size: size)
    img.addRepresentation(rep)
    return img
}

/// 自上而下坐标系的画布，输出 2x PNG
func canvas(_ name: String, _ size: CGSize, _ draw: (CGRect) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    let base = NSGraphicsContext(bitmapImageRep: rep)!
    let cg = base.cgContext
    cg.translateBy(x: 0, y: size.height)
    cg.scaleBy(x: 1, y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    draw(CGRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    let url = outDir.appendingPathComponent(name)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    print("🖼  \(url.path)  (\(Int(size.width * scale))×\(Int(size.height * scale)))")
}

func wallpaper(_ r: CGRect) {
    NSGradient(colors: [
        NSColor(calibratedRed: 0.13, green: 0.17, blue: 0.42, alpha: 1),
        NSColor(calibratedRed: 0.42, green: 0.24, blue: 0.56, alpha: 1),
        NSColor(calibratedRed: 0.89, green: 0.47, blue: 0.47, alpha: 1),
    ])!.draw(in: r, angle: -35)
}

func place(_ img: NSImage, at p: CGPoint, shadow: Bool = true) {
    NSGraphicsContext.saveGraphicsState()
    if shadow {
        let s = NSShadow()
        s.shadowBlurRadius = 22
        s.shadowOffset = NSSize(width: 0, height: -8)
        s.shadowColor = NSColor.black.withAlphaComponent(0.45)
        s.set()
    }
    img.draw(in: CGRect(origin: p, size: img.size), from: .zero, operation: .sourceOver,
             fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
}

func tinted(_ img: NSImage, _ color: NSColor) -> NSImage {
    NSImage(size: img.size, flipped: false) { r in
        img.draw(in: r)
        color.set()
        r.fill(using: .sourceAtop)
        return true
    }
}

func text(_ s: String, _ p: CGPoint, size: CGFloat = 13, weight: NSFont.Weight = .regular,
          color: NSColor = .white, mono: Bool = false) -> CGFloat {
    let font = mono ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
    let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
    a.draw(at: p)
    return a.size().width
}

func textWidth(_ s: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, mono: Bool = false) -> CGFloat {
    let font = mono ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
    return NSAttributedString(string: s, attributes: [.font: font]).size().width
}

/// 模拟菜单栏，返回状态栏图标的区域
@discardableResult
func menuBar(_ r: CGRect, highlighted: Bool) -> CGRect {
    let h: CGFloat = 26
    NSColor.black.withAlphaComponent(0.32).setFill()
    CGRect(x: 0, y: 0, width: r.width, height: h).fill()

    var x: CGFloat = 16
    x += text("\u{F8FF}", CGPoint(x: x, y: 4), size: 15) + 18
    x += text("Finder", CGPoint(x: x, y: 5), weight: .bold) + 18
    for m in ["文件", "编辑", "显示", "前往", "窗口", "帮助"] {
        x += text(m, CGPoint(x: x, y: 5)) + 18
    }

    // 右侧：时钟 / 系统图标 / 本 App
    var rx = r.width - 14
    let clock = "11月18日 周三 15:21"
    rx -= textWidth(clock)
    _ = text(clock, CGPoint(x: rx, y: 5))
    for sym in ["switch.2", "magnifyingglass", "wifi", "battery.75percent"] {
        guard let img = NSImage(systemSymbolName: sym, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) else { continue }
        rx -= img.size.width + 14
        place(tinted(img, .white), at: CGPoint(x: rx, y: (h - img.size.height) / 2), shadow: false)
    }

    let label = " " + Fmt.percent(snap.todayProgress, 3)
    let icon = tinted(MenuBarIcon.bar(progress: snap.todayProgress, working: true, beat: true), .white)
    let itemW = icon.size.width + textWidth(label, size: 12, weight: .medium, mono: true) + 12
    rx -= itemW + 12
    let item = CGRect(x: rx, y: 3, width: itemW, height: h - 6)
    if highlighted {
        NSColor.white.withAlphaComponent(0.22).setFill()
        NSBezierPath(roundedRect: item, xRadius: 5, yRadius: 5).fill()
    }
    place(icon, at: CGPoint(x: item.minX + 6, y: (h - icon.size.height) / 2), shadow: false)
    _ = text(label, CGPoint(x: item.minX + 6 + icon.size.width, y: 5.5), size: 12, weight: .medium, mono: true)
    return item
}

// MARK: - 视图

func panelChrome<V: View>(_ v: V, radius: CGFloat, highlight: Bool = false) -> some View {
    v.background(PanelBackground(radius: radius))
        .overlay(RoundedRectangle(cornerRadius: radius)
            .strokeBorder(highlight ? Color.orange.opacity(0.6) : Color.white.opacity(0.12), lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .fixedSize()
        .padding(1)
}

func full(_ mode: PrivacyMode, radius: CGFloat = 16) -> NSImage {
    renderPure(panelChrome(FullView(store: store, privacy: privacy, snap: snap, mode: mode, beat: demoNow), radius: radius))
}

func compact(_ mode: PrivacyMode) -> NSImage {
    renderPure(panelChrome(CompactView(store: store, snap: snap, mode: mode, beat: demoNow), radius: 12))
}

/// 纯 SwiftUI 内容用 ImageRenderer（能正确渲染模糊等滤镜效果）
func renderPure<V: View>(_ view: V) -> NSImage {
    MainActor.assumeIsolated {
        let r = ImageRenderer(content: view)
        r.scale = scale
        return r.nsImage!
    }
}

// MARK: - 1. 总览

let fullPercent = full(.percent)
let compactPercent = compact(.percent)
do {
    let size = CGSize(width: 900, height: 330)
    canvas("overview.png", size) { r in
        wallpaper(r)
        menuBar(r, highlighted: false)
        let fx = r.width - fullPercent.size.width - 28
        place(fullPercent, at: CGPoint(x: fx, y: 50))
        let cx = fx - compactPercent.size.width - 48
        place(compactPercent, at: CGPoint(x: cx, y: 50))
        for (label, x, w, y) in [("完整模式", fx, fullPercent.size.width, 50 + fullPercent.size.height),
                                 ("紧凑模式（双击悬浮窗切换）", cx, compactPercent.size.width, 50 + compactPercent.size.height)] {
            _ = text(label, CGPoint(x: x + (w - textWidth(label, weight: .semibold)) / 2, y: y + 12), weight: .semibold)
        }
    }
}

// MARK: - 2. 隐私显示方式

do {
    let modes: [(PrivacyMode, String)] = [
        (.percent, "只显示百分比（默认）"), (.hidden, "完全隐藏金额"),
        (.blur, "模糊金额"), (.plain, "明文金额"),
    ]
    let imgs = modes.map { full($0.0) }
    let gap: CGFloat = 28, pad: CGFloat = 36
    let w = imgs[0].size.width, h = imgs.map(\.size.height).max()!
    let size = CGSize(width: pad * 2 + w * 2 + gap, height: pad * 2 + (h + 34) * 2 + gap)
    canvas("privacy.png", size) { r in
        wallpaper(r)
        for (i, img) in imgs.enumerated() {
            let x = pad + CGFloat(i % 2) * (w + gap)
            let y = pad + CGFloat(i / 2) * (h + 34 + gap)
            place(img, at: CGPoint(x: x, y: y))
            let label = modes[i].1
            _ = text(label, CGPoint(x: x + (w - textWidth(label, weight: .semibold)) / 2, y: y + h + 10), weight: .semibold)
        }
    }
}

// MARK: - 3. 菜单栏 + 下拉面板

do {
    let pop = full(.percent, radius: 12)
    let size = CGSize(width: 900, height: pop.size.height + 70)
    canvas("menubar.png", size) { r in
        wallpaper(r)
        let item = menuBar(r, highlighted: true)
        let x = min(max(item.midX - pop.size.width / 2, 8), r.width - pop.size.width - 8)
        place(pop, at: CGPoint(x: x, y: 32))
    }
}

// MARK: - 4. 设置窗口

do {
    let settings = render(SettingsView(store: store, ui: SettingsState(), updater: Updater(store: store)),
                          appearance: .aqua)
    let titleH: CGFloat = 28, pad: CGFloat = 40
    let win = CGSize(width: settings.size.width, height: settings.size.height + titleH)
    let size = CGSize(width: win.width + pad * 2, height: win.height + pad * 2)
    canvas("settings.png", size) { r in
        wallpaper(r)
        let frame = CGRect(origin: CGPoint(x: pad, y: pad), size: win)
        let path = NSBezierPath(roundedRect: frame, xRadius: 10, yRadius: 10)

        NSGraphicsContext.saveGraphicsState()
        let s = NSShadow()
        s.shadowBlurRadius = 30
        s.shadowOffset = NSSize(width: 0, height: -10)
        s.shadowColor = NSColor.black.withAlphaComponent(0.5)
        s.set()
        NSColor.windowBackgroundColor.usingColorSpace(.deviceRGB)!.setFill()
        NSColor(calibratedWhite: 0.93, alpha: 1).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
        CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: titleH).fill()
        for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            c.setFill()
            NSBezierPath(ovalIn: CGRect(x: frame.minX + 12 + CGFloat(i) * 20, y: frame.minY + 8, width: 12, height: 12)).fill()
        }
        let title = "工作进度 · 设置"
        _ = text(title, CGPoint(x: frame.midX - textWidth(title, weight: .semibold) / 2, y: frame.minY + 6),
                 weight: .semibold, color: NSColor(calibratedWhite: 0.25, alpha: 1))
        place(settings, at: CGPoint(x: frame.minX, y: frame.minY + titleH), shadow: false)
        NSGraphicsContext.restoreGraphicsState()
    }
}

// 清理演示数据写入的偏好设置（本工具独立的域，与 App 无关）
if let domain = Bundle.main.bundleIdentifier ?? Optional(ProcessInfo.processInfo.processName) {
    UserDefaults.standard.removePersistentDomain(forName: domain)
}
print("✅ 截图已生成到 \(outDir.path)")
