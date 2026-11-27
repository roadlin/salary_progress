import SwiftUI
import AppKit
import Combine
import ServiceManagement

// MARK: - 毛玻璃背景

struct VisualEffect: NSViewRepresentable {
    var radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.maskImage = Self.mask(radius)
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.maskImage = Self.mask(radius)
    }

    static func mask(_ r: CGFloat) -> NSImage {
        let edge = 2 * r + 1
        let img = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.set()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
    }
}

/// 悬浮窗 / 面板背景：平时用系统毛玻璃；生成 README 截图时（离屏渲染拿不到桌面）换成纯色
struct PanelBackground: View {
    static var snapshotMode = false
    var radius: CGFloat

    var body: some View {
        if Self.snapshotMode {
            RoundedRectangle(cornerRadius: radius).fill(Color(white: 0.12).opacity(0.94))
        } else {
            VisualEffect(radius: radius)
        }
    }
}

// MARK: - 小组件

struct ProgressBar: View {
    var value: Double
    var colors: [Color]
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(value > 0 ? height : 0, geo.size.width * min(max(value, 0), 1)))
                    .animation(.linear(duration: 0.9), value: value)
            }
        }
        .frame(height: height)
    }
}

/// 每秒跳一次的“心跳”圆点：不暴露任何数字，但能感受到时间在变成钱
struct PulseDot: View {
    var beat: Date
    var active: Bool

    var body: some View {
        let color: Color = active ? .green : .gray
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .background(
                Circle()
                    .fill(color)
                    .keyframeAnimator(initialValue: 0.0, trigger: beat) { content, v in
                        content.scaleEffect(1 + v * 1.8).opacity(active ? 1 - v : 0)
                    } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(0.0, duration: 0.01)
                            LinearKeyframe(1.0, duration: 0.85)
                        }
                    }
            )
    }
}

/// 主数字：根据隐私模式显示金额 / 百分比 / 模糊 / 遮罩
struct HeroNumber: View {
    @ObservedObject var store: SalaryStore
    var snap: Snapshot
    var mode: PrivacyMode
    var size: CGFloat

    var body: some View {
        Group {
            switch mode {
            case .plain:
                Text(Fmt.money(snap.todayEarned, store.currency, store.decimals))
                    .contentTransition(.numericText(value: snap.todayEarned))
            case .percent:
                Text(Fmt.percent(snap.todayProgress, 4))
                    .contentTransition(.numericText(value: snap.todayProgress))
            case .blur:
                Text(Fmt.money(snap.todayEarned, store.currency, store.decimals))
                    .contentTransition(.numericText(value: snap.todayEarned))
                    .blur(radius: size * 0.3)
            case .hidden:
                Text("\(store.currency) ••••••")
            }
        }
        .font(.system(size: size, weight: .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(LinearGradient(colors: [.green, .mint], startPoint: .leading, endPoint: .trailing))
        .animation(.snappy, value: snap.todayEarned)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

// MARK: - 悬浮窗主体

struct FloatingView: View {
    @ObservedObject var store: SalaryStore
    @ObservedObject var ticker: Ticker
    @ObservedObject var privacy: PrivacyState

    var body: some View {
        let snap = Calculator.compute(store, now: ticker.now)
        let mode = privacy.effectiveMode(store)
        Group {
            if store.compact {
                CompactView(store: store, snap: snap, mode: mode, beat: ticker.now)
            } else {
                FullView(store: store, privacy: privacy, snap: snap, mode: mode, beat: ticker.now)
            }
        }
        .background(PanelBackground(radius: store.compact ? 12 : 16))
        .overlay(
            RoundedRectangle(cornerRadius: store.compact ? 12 : 16)
                .strokeBorder(privacy.revealed && mode == .plain ? Color.orange.opacity(0.6) : Color.white.opacity(0.12),
                              lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }
}

struct StatusBadge: View {
    var snap: Snapshot

    var body: some View {
        let (text, color): (String, Color) = {
            if !snap.configValid { return ("时间配置有误", .red) }
            switch snap.status {
            case .dayOff:  return ("休息日 😴", .purple)
            case .before:  return ("距上班 \(Fmt.hms(snap.secondsToNext))", .blue)
            case .working: return ((snap.earlyToday ? "距提前下班 " : "距下班 ") + Fmt.hms(snap.secondsToNext), .green)
            case .lunch:   return ("午休中 \(Fmt.hms(snap.secondsToNext))", .orange)
            case .after:   return ("已下班 🎉", .pink)
            }
        }()
        Text(text)
            .monospacedDigit()
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.18)))
    }
}

struct FullView: View {
    @ObservedObject var store: SalaryStore
    @ObservedObject var privacy: PrivacyState
    var snap: Snapshot
    var mode: PrivacyMode
    var beat: Date

    private var plain: Bool { mode == .plain }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                PulseDot(beat: beat, active: snap.status == .working)
                Text(plain ? "今日已赚" : "今日进度").font(.system(size: 12)).foregroundStyle(.secondary)
                if privacy.autoTriggered {
                    Image(systemName: "tv").font(.system(size: 10)).foregroundStyle(.orange)
                        .help("检测到投屏 / 外接显示器，已自动隐藏金额")
                } else if !plain {
                    Image(systemName: "eye.slash").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer()
                StatusBadge(snap: snap)
            }

            HeroNumber(store: store, snap: snap, mode: mode, size: 30)

            ProgressBar(value: snap.todayProgress, colors: [.green, .mint])
            HStack {
                if plain {
                    Text("今日进度 \(Fmt.percent(snap.todayProgress))")
                    Spacer()
                    Text("日薪 \(Fmt.money(snap.daily, store.currency, 2))")
                } else {
                    Text("已工作 \(Fmt.hms(snap.workedSeconds))")
                    Spacer()
                    Text("剩余 \(Fmt.hms(snap.status == .dayOff || !snap.configValid ? 0 : max(0, snap.effectiveSeconds - snap.workedSeconds)))")
                }
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()

            Divider().opacity(0.5)

            HStack {
                Text("本月").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                if plain {
                    Text(Fmt.money(snap.monthEarned, store.currency, 2))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("/ \(Fmt.money(store.monthlySalary, store.currency, 0))")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    Text(Fmt.percent(snap.monthProgress, 4))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            }
            ProgressBar(value: snap.monthProgress, colors: [.orange, .yellow], height: 6)
            HStack {
                if plain {
                    Text("每秒 +\(Fmt.money(snap.perSecond, store.currency, 4))")
                } else {
                    Text(hint)
                }
                Spacer()
                Text("第 \(snap.workdayIndex)/\(snap.workdaysTotal) 个工作日")
            }
            .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()

            if snap.earlyToday {
                Text("🎈 今天 \(String(format: "%02d:%02d", snap.todayEndMinutes / 60, snap.todayEndMinutes % 60)) 提前下班")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.yellow)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private var hint: String {
        if privacy.autoTriggered { return "投屏中 · 金额已锁定" }
        switch store.revealMode {
        case 1: return "悬停并按住 ⌥ 查看"
        case 2: return "鼠标悬停查看"
        default: return "隐私模式"
        }
    }
}

struct CompactView: View {
    @ObservedObject var store: SalaryStore
    var snap: Snapshot
    var mode: PrivacyMode
    var beat: Date

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 7) {
                PulseDot(beat: beat, active: snap.status == .working)
                HeroNumber(store: store, snap: snap, mode: mode, size: 15)
                Spacer(minLength: 4)
                Text(mode == .percent ? Fmt.hms(snap.secondsToNext) : Fmt.percent(snap.todayProgress))
                    .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
            }
            ProgressBar(value: snap.todayProgress, colors: [.green, .mint], height: 4)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(width: 210)
    }
}

// MARK: - 菜单栏详情面板

struct PopoverView: View {
    @ObservedObject var store: SalaryStore
    @ObservedObject var ticker: Ticker
    @ObservedObject var privacy: PrivacyState

    var body: some View {
        let snap = Calculator.compute(store, now: ticker.now)
        FullView(store: store, privacy: privacy, snap: snap, mode: privacy.effectiveMode(store), beat: ticker.now)
            .background(PanelBackground(radius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(privacy.revealed ? Color.orange.opacity(0.6) : Color.white.opacity(0.12), lineWidth: 1)
            )
            .environment(\.colorScheme, .dark)
            .fixedSize()
    }
}

// MARK: - 设置

/// 设置页临时 UI 状态（用 ObservableObject 代替 @State，兼容仅安装 Command Line Tools 的新版 macOS SDK，避免缺少 SwiftUIMacros 插件导致 swiftc 编译失败）
final class SettingsState: ObservableObject {
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var launchError: String?
    @Published var showSalary = false
    @Published var newOverrideDate = Date()
    @Published var newOverrideTime = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: Date()) ?? Date()
}

struct SettingsView: View {
    @ObservedObject var store: SalaryStore
    @ObservedObject var ui: SettingsState
    @ObservedObject var updater: Updater

    private static let dayLabelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f
    }()

    private func dayLabel(_ key: String) -> String {
        guard let date = SalaryStore.dayKeyFormatter.date(from: key) else { return key }
        let label = Self.dayLabelFormatter.string(from: date)
        return Calendar.current.isDateInToday(date) ? label + "（今天）" : label
    }

    private func minutesToDate(_ m: Int) -> Date {
        Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
    }

    private func dateToMinutes(_ d: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private func weekdayRuleOn(_ wd: Int) -> Binding<Bool> {
        Binding(
            get: { store.weekdayEndOverrides[String(wd)] != nil },
            set: { on in
                if on { store.weekdayEndOverrides[String(wd)] = max(store.startMinutes + 60, store.endMinutes - 60) }
                else { store.weekdayEndOverrides.removeValue(forKey: String(wd)) }
            }
        )
    }

    private func weekdayRuleTime(_ wd: Int) -> Binding<Date> {
        Binding(
            get: { minutesToDate(store.weekdayEndOverrides[String(wd)] ?? store.endMinutes) },
            set: { store.weekdayEndOverrides[String(wd)] = dateToMinutes($0) }
        )
    }

    private func dateRuleTime(_ key: String) -> Binding<Date> {
        Binding(
            get: { minutesToDate(store.dateEndOverrides[key] ?? store.endMinutes) },
            set: { store.dateEndOverrides[key] = dateToMinutes($0) }
        )
    }

    private let weekdayItems: [(Int, String)] = [(2, "一"), (3, "二"), (4, "三"), (5, "四"), (6, "五"), (7, "六"), (1, "日")]

    var body: some View {
        let snap = Calculator.compute(store, now: Date())
        Form {
            Section {
                Picker("悬浮窗显示", selection: $store.privacyMode) {
                    ForEach(PrivacyMode.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }
                Picker("临时查看金额", selection: $store.revealMode) {
                    Text("不允许").tag(0)
                    Text("鼠标悬停 + 按住 ⌥").tag(1)
                    Text("鼠标悬停即显示").tag(2)
                }
                .disabled(store.privacyMode == PrivacyMode.plain.rawValue)
                Toggle("投屏 / 镜像显示时自动隐藏金额", isOn: $store.autoPrivacyMirroring)
                Toggle("连接任意外接显示器时自动隐藏金额", isOn: $store.autoPrivacyExternal)
                Toggle(isOn: $store.hideFromCapture) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("截图 / 录屏 / 共享屏幕时隐藏窗口")
                        Text(store.hideFromCapture ? "当前：截图里看不到悬浮窗和面板" : "当前：截图里会正常显示悬浮窗（请注意金额是否可见）")
                            .font(.caption).foregroundStyle(store.hideFromCapture ? Color.secondary : Color.orange)
                    }
                }
                LabeledContent("老板键", value: "⌃ ⌥ H  一键隐藏 / 显示悬浮窗")
            } header: {
                Text("隐私")
            } footer: {
                Text("菜单栏同样遵循隐私设置：百分比模式只显示百分比，模糊 / 隐藏模式只显示图标。部分新版会议 / 录屏软件可能无视“不被捕获”设置，共享屏幕前建议按一下老板键。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("薪资") {
                if ui.showSalary {
                    TextField("月工资", value: $store.monthlySalary, format: .number)
                    TextField("货币符号", text: $store.currency)
                } else {
                    LabeledContent("月工资") {
                        HStack {
                            Text("••••••").foregroundStyle(.secondary)
                            Button("显示 / 修改") { ui.showSalary = true }
                        }
                    }
                }
                Picker("计薪天数", selection: $store.dayMode) {
                    Text("按本月实际工作日（\(snap.workdaysTotal) 天）").tag(0)
                    Text("固定天数").tag(1)
                }
                if store.dayMode == 1 {
                    TextField("每月计薪天数", value: $store.fixedDays, format: .number)
                }
            }

            Section("工作日") {
                HStack(spacing: 6) {
                    Text("每周")
                    Spacer()
                    ForEach(weekdayItems, id: \.0) { item in
                        Toggle(item.1, isOn: weekdayBinding(item.0)).toggleStyle(.button)
                    }
                }
            }

            Section("工作时间") {
                DatePicker("上班时间", selection: timeBinding(\.startMinutes), displayedComponents: .hourAndMinute)
                DatePicker("下班时间", selection: timeBinding(\.endMinutes), displayedComponents: .hourAndMinute)
                if !snap.configValid {
                    Text("⚠️ 下班时间需晚于上班时间").foregroundStyle(.red).font(.caption)
                }
                Toggle("扣除午休（午休不计薪）", isOn: $store.lunchEnabled)
                if store.lunchEnabled {
                    DatePicker("午休开始", selection: timeBinding(\.lunchStartMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("午休结束", selection: timeBinding(\.lunchEndMinutes), displayedComponents: .hourAndMinute)
                }
            }

            Section {
                ForEach(weekdayItems.filter { store.workdays.contains($0.0) }, id: \.0) { item in
                    HStack {
                        Toggle("每周\(item.1)提前下班", isOn: weekdayRuleOn(item.0))
                        Spacer()
                        if store.weekdayEndOverrides[String(item.0)] != nil {
                            DatePicker("", selection: weekdayRuleTime(item.0), displayedComponents: .hourAndMinute)
                                .labelsHidden()
                        }
                    }
                }
            } header: {
                Text("提前下班 · 每周规则")
            }

            Section {
                let keys = store.dateEndOverrides.keys.sorted()
                if keys.isEmpty {
                    Text("暂无，可在下方添加").foregroundStyle(.secondary)
                }
                ForEach(keys, id: \.self) { key in
                    HStack {
                        Text(dayLabel(key))
                        Spacer()
                        DatePicker("", selection: dateRuleTime(key), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        Button {
                            store.dateEndOverrides.removeValue(forKey: key)
                        } label: {
                            Image(systemName: "trash").foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                HStack {
                    DatePicker("日期", selection: $ui.newOverrideDate, in: Calendar.current.startOfDay(for: Date())...,
                               displayedComponents: .date)
                    DatePicker("", selection: $ui.newOverrideTime, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Button("添加") {
                        let c = Calendar.current.dateComponents([.hour, .minute], from: ui.newOverrideTime)
                        store.dateEndOverrides[SalaryStore.dayKey(ui.newOverrideDate)] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                    }
                }
            } header: {
                Text("提前下班 · 指定日期")
            } footer: {
                Text("指定日期优先于每周规则，也可以用来设置晚下班。日薪不变：下班早了，当天每秒挣得更快。过去月份的记录会自动清理。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("显示桌面悬浮窗", isOn: $store.showPanel)
                Picker("菜单栏样式", selection: $store.menuBarStyle) {
                    Text("进度条 + 文字").tag(0)
                    Text("仅文字").tag(1)
                    Text("仅进度条").tag(2)
                    Text("仅图标").tag(3)
                }
                Picker("菜单栏文字", selection: $store.menuBarText) {
                    Text("跟随隐私设置（金额 / 百分比）").tag(0)
                    Text("下班倒计时（不含金额）").tag(1)
                }
                .disabled(store.menuBarStyle >= 2)
            } header: {
                Text("菜单栏")
            } footer: {
                Text("关闭桌面悬浮窗即可只常驻菜单栏。左键点击菜单栏查看详情面板（按住 ⌥ 可临时查看金额），右键打开菜单。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("外观与行为") {
                Toggle("紧凑模式（双击悬浮窗也可切换）", isOn: $store.compact)
                Stepper("金额小数位：\(store.decimals)", value: $store.decimals, in: 0...4)
                HStack {
                    Text("不透明度")
                    Slider(value: $store.opacity, in: 0.3...1)
                    Text("\(Int(store.opacity * 100))%").monospacedDigit().frame(width: 40)
                }
                Toggle("开机自动启动", isOn: Binding(get: { ui.launchAtLogin }, set: setLaunchAtLogin))
                if let launchError = ui.launchError { Text(launchError).foregroundStyle(.red).font(.caption) }
            }

            Section {
                Toggle("自动检查更新（每天一次）", isOn: $store.autoCheckUpdates)
                LabeledContent("当前版本", value: updater.versionText)
                HStack {
                    Text(updater.statusText)
                        .font(.caption)
                        .foregroundStyle(updaterStatusColor)
                        .lineLimit(2)
                    Spacer()
                    if case .available = updater.status {
                        Button(updater.canSelfUpdate ? "立即更新" : "打开 GitHub") { updater.performUpdate() }
                            .buttonStyle(.borderedProminent)
                    }
                    Button("检查更新") { updater.check(.settings) }
                        .disabled(updater.isBusy)
                }
            } header: {
                Text("更新")
            } footer: {
                Text("检查更新只会请求 GitHub API 获取最新提交记录，不会上传任何数据；关闭自动检查后不会有任何联网请求。更新时在源码目录执行 git pull 并重新编译安装，设置会保留。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if ui.showSalary {
                Section("换算预览") {
                    LabeledContent("日薪", value: Fmt.money(snap.daily, store.currency, 2))
                    LabeledContent("时薪", value: Fmt.money(snap.hourly, store.currency, 2))
                    LabeledContent("每分钟", value: Fmt.money(snap.perSecond * 60, store.currency, 3))
                    LabeledContent("每秒", value: Fmt.money(snap.perSecond, store.currency, 4))
                    Button("隐藏金额") { ui.showSalary = false }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 720)
        .onDisappear { ui.showSalary = false }
    }

    private func weekdayBinding(_ wd: Int) -> Binding<Bool> {
        Binding(
            get: { store.workdays.contains(wd) },
            set: { on in
                var set = Set(store.workdays)
                if on { set.insert(wd) } else { set.remove(wd) }
                store.workdays = set.sorted()
            }
        )
    }

    private func timeBinding(_ kp: ReferenceWritableKeyPath<SalaryStore, Int>) -> Binding<Date> {
        Binding(
            get: {
                let m = store[keyPath: kp]
                return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                store[keyPath: kp] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }

    private var updaterStatusColor: Color {
        switch updater.status {
        case .available: return .orange
        case .failed: return .red
        case .upToDate: return .green
        default: return .secondary
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            ui.launchError = nil
        } catch {
            ui.launchError = "设置失败：\(error.localizedDescription)（建议把 App 放到「应用程序」文件夹后再试）"
        }
        ui.launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
