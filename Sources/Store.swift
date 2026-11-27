import Foundation
import Combine

/// 所有用户配置，自动持久化到 UserDefaults
final class SalaryStore: ObservableObject {
    static let shared = SalaryStore()
    private let d = UserDefaults.standard

    @Published var monthlySalary: Double { didSet { d.set(monthlySalary, forKey: "monthlySalary") } }
    @Published var currency: String { didSet { d.set(currency, forKey: "currency") } }
    /// 0 = 按本月实际工作日自动计算；1 = 固定天数（如 21.75）
    @Published var dayMode: Int { didSet { d.set(dayMode, forKey: "dayMode") } }
    @Published var fixedDays: Double { didSet { d.set(fixedDays, forKey: "fixedDays") } }
    /// Calendar weekday：1=周日 … 7=周六
    @Published var workdays: [Int] { didSet { d.set(workdays, forKey: "workdays") } }
    /// 以“当天第几分钟”存储
    @Published var startMinutes: Int { didSet { d.set(startMinutes, forKey: "startMinutes") } }
    @Published var endMinutes: Int { didSet { d.set(endMinutes, forKey: "endMinutes") } }
    @Published var lunchEnabled: Bool { didSet { d.set(lunchEnabled, forKey: "lunchEnabled") } }
    @Published var lunchStartMinutes: Int { didSet { d.set(lunchStartMinutes, forKey: "lunchStartMinutes") } }
    @Published var lunchEndMinutes: Int { didSet { d.set(lunchEndMinutes, forKey: "lunchEndMinutes") } }
    @Published var decimals: Int { didSet { d.set(decimals, forKey: "decimals") } }
    @Published var opacity: Double { didSet { d.set(opacity, forKey: "opacity") } }
    @Published var compact: Bool { didSet { d.set(compact, forKey: "compact") } }
    @Published var menuBarShowsAmount: Bool { didSet { d.set(menuBarShowsAmount, forKey: "menuBarShowsAmount") } }
    /// 是否显示桌面悬浮窗（关闭后只常驻菜单栏）
    @Published var showPanel: Bool { didSet { d.set(showPanel, forKey: "showPanel") } }
    /// 0 = 进度条 + 文字；1 = 仅文字；2 = 仅进度条；3 = 仅图标
    @Published var menuBarStyle: Int { didSet { d.set(menuBarStyle, forKey: "menuBarStyle") } }
    /// 0 = 跟随隐私设置（金额 / 百分比）；1 = 下班倒计时（不含金额）
    @Published var menuBarText: Int { didSet { d.set(menuBarText, forKey: "menuBarText") } }

    // 隐私
    @Published var privacyMode: Int { didSet { d.set(privacyMode, forKey: "privacyMode") } }
    /// 0 = 不允许查看；1 = 悬停 + 按住 ⌥；2 = 悬停即显示
    @Published var revealMode: Int { didSet { d.set(revealMode, forKey: "revealMode") } }
    @Published var autoPrivacyMirroring: Bool { didSet { d.set(autoPrivacyMirroring, forKey: "autoPrivacyMirroring") } }
    @Published var autoPrivacyExternal: Bool { didSet { d.set(autoPrivacyExternal, forKey: "autoPrivacyExternal") } }
    @Published var hideFromCapture: Bool { didSet { d.set(hideFromCapture, forKey: "hideFromCapture") } }
    /// 每天自动检查一次 GitHub 上是否有新版本（默认关闭，关闭时不发任何网络请求）
    @Published var autoCheckUpdates: Bool { didSet { d.set(autoCheckUpdates, forKey: "autoCheckUpdates") } }

    /// 每周固定提前下班：weekday(字符串) -> 下班分钟
    @Published var weekdayEndOverrides: [String: Int] { didSet { d.set(weekdayEndOverrides, forKey: "weekdayEndOverrides") } }
    /// 指定日期调整下班：yyyy-MM-dd -> 下班分钟（优先级高于每周规则）
    @Published var dateEndOverrides: [String: Int] { didSet { d.set(dateEndOverrides, forKey: "dateEndOverrides") } }

    static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date) -> String { dayKeyFormatter.string(from: date) }

    /// 某天实际下班时间（分钟）及是否为提前下班
    func endMinutes(for date: Date) -> (minutes: Int, adjusted: Bool) {
        if let m = dateEndOverrides[Self.dayKey(date)] { return (m, m != endMinutes) }
        let wd = Calendar.current.component(.weekday, from: date)
        if let m = weekdayEndOverrides[String(wd)] { return (m, m != endMinutes) }
        return (endMinutes, false)
    }

    var configured: Bool {
        get { d.bool(forKey: "configured") }
        set { d.set(newValue, forKey: "configured") }
    }

    private init() {
        d.register(defaults: [
            "monthlySalary": 10000.0,
            "currency": "¥",
            "dayMode": 0,
            "fixedDays": 21.75,
            "workdays": [2, 3, 4, 5, 6],
            "startMinutes": 9 * 60 + 30,
            "endMinutes": 18 * 60 + 30,
            "lunchEnabled": true,
            "lunchStartMinutes": 12 * 60,
            "lunchEndMinutes": 13 * 60 + 30,
            "decimals": 3,
            "opacity": 0.95,
            "compact": false,
            "menuBarShowsAmount": true,
            "weekdayEndOverrides": [String: Int](),
            "dateEndOverrides": [String: Int](),
            "showPanel": true,
            "menuBarStyle": 0,
            "menuBarText": 0,
            "privacyMode": PrivacyMode.percent.rawValue,
            "revealMode": 1,
            "autoPrivacyMirroring": true,
            "autoPrivacyExternal": false,
            "hideFromCapture": true,
            "autoCheckUpdates": false,
        ])
        privacyMode = d.integer(forKey: "privacyMode")
        revealMode = d.integer(forKey: "revealMode")
        autoPrivacyMirroring = d.bool(forKey: "autoPrivacyMirroring")
        autoPrivacyExternal = d.bool(forKey: "autoPrivacyExternal")
        hideFromCapture = d.bool(forKey: "hideFromCapture")
        autoCheckUpdates = d.bool(forKey: "autoCheckUpdates")
        monthlySalary = d.double(forKey: "monthlySalary")
        currency = d.string(forKey: "currency") ?? "¥"
        dayMode = d.integer(forKey: "dayMode")
        fixedDays = d.double(forKey: "fixedDays")
        workdays = (d.array(forKey: "workdays") as? [Int]) ?? [2, 3, 4, 5, 6]
        startMinutes = d.integer(forKey: "startMinutes")
        endMinutes = d.integer(forKey: "endMinutes")
        lunchEnabled = d.bool(forKey: "lunchEnabled")
        lunchStartMinutes = d.integer(forKey: "lunchStartMinutes")
        lunchEndMinutes = d.integer(forKey: "lunchEndMinutes")
        decimals = d.integer(forKey: "decimals")
        opacity = d.double(forKey: "opacity")
        compact = d.bool(forKey: "compact")
        menuBarShowsAmount = d.bool(forKey: "menuBarShowsAmount")
        weekdayEndOverrides = (d.dictionary(forKey: "weekdayEndOverrides") as? [String: Int]) ?? [:]
        // 自动清理本月之前的指定日期
        let monthStart = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
        let cutoff = Self.dayKey(monthStart)
        dateEndOverrides = ((d.dictionary(forKey: "dateEndOverrides") as? [String: Int]) ?? [:]).filter { $0.key >= cutoff }
        showPanel = d.bool(forKey: "showPanel")
        menuBarStyle = d.integer(forKey: "menuBarStyle")
        menuBarText = d.integer(forKey: "menuBarText")
    }
}

/// 每秒触发一次（对齐到整秒），菜单展开/拖动时也不暂停
final class Ticker: ObservableObject {
    @Published var now = Date()
    private var timer: Timer?

    init() {
        let firstFire = Date(timeIntervalSinceReferenceDate: ceil(Date().timeIntervalSinceReferenceDate))
        let t = Timer(fire: firstFire, interval: 1, repeats: true) { [weak self] _ in
            self?.now = Date()
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
