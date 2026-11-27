import AppKit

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
