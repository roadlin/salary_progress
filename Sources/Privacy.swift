import AppKit
import Carbon
import CoreGraphics

/// 金额展示方式
enum PrivacyMode: Int, CaseIterable {
    case plain = 0      // 明文金额
    case percent = 1    // 只显示百分比（不出现任何金额）
    case blur = 2       // 金额高斯模糊，只能看到数字在跳动
    case hidden = 3     // 金额完全遮罩

    var title: String {
        switch self {
        case .plain:   return "明文金额"
        case .percent: return "只显示百分比（推荐）"
        case .blur:    return "模糊金额（只看跳动）"
        case .hidden:  return "完全隐藏金额"
        }
    }
}

/// 运行时隐私状态（不持久化）
final class PrivacyState: ObservableObject {
    /// 鼠标悬停在悬浮窗上
    @Published var hovering = false
    /// 临时显示明文（悬停 / 悬停 + ⌥）
    @Published var revealed = false
    /// 检测到投屏 / 镜像 / 外接显示器而自动进入隐私
    @Published var autoTriggered = false
    /// 老板键隐藏中
    @Published var panic = false

    /// 悬浮窗实际使用的展示方式
    func effectiveMode(_ store: SalaryStore) -> PrivacyMode {
        let base = PrivacyMode(rawValue: store.privacyMode) ?? .percent
        if autoTriggered {
            // 投屏时禁止临时显示，且明文强制降级为百分比
            return base == .plain ? .percent : base
        }
        if revealed { return .plain }
        return base
    }

    /// 菜单栏使用的展示方式（菜单栏不支持临时显示）
    func menuBarMode(_ store: SalaryStore) -> PrivacyMode? {
        if panic { return nil }
        let base = PrivacyMode(rawValue: store.privacyMode) ?? .percent
        if autoTriggered && base == .plain { return .percent }
        return base
    }
}

enum DisplayDetector {
    /// mirrored: 有显示器处于镜像（常见于投影仪 / 投屏）; external: 存在非内建显示器
    static func state() -> (mirrored: Bool, external: Bool) {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        guard count > 0 else { return (false, false) }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        let mirrored = ids.contains { CGDisplayIsInMirrorSet($0) != 0 }
        let external = ids.contains { CGDisplayIsBuiltin($0) == 0 }
        return (mirrored, external)
    }
}

/// 全局快捷键（Carbon，无需辅助功能权限）
final class HotKey {
    private static var handler: (() -> Void)?
    private var ref: EventHotKeyRef?

    init(keyCode: Int, modifiers: Int, handler: @escaping () -> Void) {
        HotKey.handler = handler
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.handler?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x53505259), id: 1)
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
    }
}
