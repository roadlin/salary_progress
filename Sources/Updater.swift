import AppKit
import Combine

/// 检查更新：对比编译时记录的 git commit 与 GitHub main 分支；一键更新 = 在源码目录 git pull + 重新编译安装
final class Updater: ObservableObject {
    static let repo = "roadlin/salary_progress"
    static let repoURL = URL(string: "https://github.com/\(repo)")!
    static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/SalaryProgress-update.log")

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(count: Int)
        case updating
        case failed(String)
    }

    /// 谁触发的检查：决定结果是否弹窗
    enum Trigger {
        case auto       // 定时检查：只有发现新版本（且未跳过）才弹窗
        case menu       // 菜单栏「检查更新…」：任何结果都弹窗
        case settings   // 设置页按钮：结果只显示在设置页里
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var latestSHA: String?
    @Published private(set) var latestMessages: [String] = []

    let localSHA: String
    let sourceDir: String
    let buildDate: String
    let version: String

    private let store: SalaryStore
    private let d = UserDefaults.standard
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()

    init(store: SalaryStore) {
        self.store = store
        let info = Bundle.main.infoDictionary ?? [:]
        localSHA = info["SPGitCommit"] as? String ?? ""
        sourceDir = info["SPSourceDir"] as? String ?? ""
        buildDate = info["SPBuildDate"] as? String ?? ""
        version = info["CFBundleShortVersionString"] as? String ?? "dev"
    }

    var versionText: String {
        var s = "v\(version)"
        if !localSHA.isEmpty { s += " (\(localSHA.prefix(7)))" }
        if !buildDate.isEmpty { s += " · \(buildDate) 编译" }
        return s
    }

    var lastChecked: Date? {
        let t = d.double(forKey: "lastUpdateCheck")
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// 能否在本机直接更新：编译时的源码目录还在，并且是 git 仓库
    var canSelfUpdate: Bool {
        let fm = FileManager.default
        return !sourceDir.isEmpty
            && fm.fileExists(atPath: sourceDir + "/.git")
            && fm.isExecutableFile(atPath: sourceDir + "/install.sh")
            && fm.isExecutableFile(atPath: sourceDir + "/build.sh")
    }

    var isBusy: Bool { status == .checking || status == .updating }

    var statusText: String {
        switch status {
        case .idle:
            if let t = lastChecked { return "上次检查：" + Self.relative(t) }
            return "尚未检查"
        case .checking: return "正在检查…"
        case .upToDate: return "已是最新版本"
        case .available(let n): return "发现新版本（\(n) 个新提交）"
        case .updating: return "正在更新，完成后会自动重启…"
        case .failed(let msg): return msg
        }
    }

    // MARK: 定时检查

    func start() {
        // 每小时看一眼是否已满 24 小时；开关关闭时什么都不做（不发任何网络请求）
        let t = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.autoCheckIfDue() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.autoCheckIfDue() }

        // 刚打开开关时立即检查一次
        store.$autoCheckUpdates.dropFirst().removeDuplicates().filter { $0 }.sink { [weak self] _ in
            DispatchQueue.main.async { self?.check(.auto) }
        }.store(in: &bag)
    }

    private func autoCheckIfDue() {
        guard store.autoCheckUpdates else { return }
        if let t = lastChecked, Date().timeIntervalSince(t) < 24 * 3600 { return }
        check(.auto)
    }

    // MARK: 检查

    func check(_ trigger: Trigger) {
        guard !isBusy else { return }
        guard !localSHA.isEmpty else {
            status = .failed("当前 App 没有记录版本号（不是用 git 源码编译的），请手动更新")
            if trigger == .menu { presentResult(trigger) }
            return
        }
        status = .checking

        // compare/<本地>...main：main 比本地多几个提交
        let url = URL(string: "https://api.github.com/repos/\(Self.repo)/compare/\(localSHA)...main")!
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("SalaryProgress/\(version)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, error in
            DispatchQueue.main.async {
                self?.handle(data: data, response: resp, error: error, trigger: trigger)
            }
        }.resume()
    }

    private func handle(data: Data?, response: URLResponse?, error: Error?, trigger: Trigger) {
        d.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0

        if let error {
            status = .failed("检查失败：\(error.localizedDescription)")
        } else if code == 404 {
            status = .failed("GitHub 上找不到当前版本（本地有未推送的提交？）")
        } else if code == 403 || code == 429 {
            status = .failed("GitHub 请求过于频繁，请稍后再试")
        } else if code != 200 {
            status = .failed("检查失败（HTTP \(code)）")
        } else if let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let ahead = json["ahead_by"] as? Int ?? 0
            let commits = json["commits"] as? [[String: Any]] ?? []
            if ahead > 0 {
                latestSHA = commits.last?["sha"] as? String
                latestMessages = commits.reversed().compactMap {
                    (($0["commit"] as? [String: Any])?["message"] as? String)?
                        .split(separator: "\n").first.map(String.init)
                }
                status = .available(count: ahead)
            } else {
                status = .upToDate
            }
        } else {
            status = .failed("检查失败：无法解析 GitHub 返回的数据")
        }
        presentResult(trigger)
    }

    // MARK: 弹窗

    private func presentResult(_ trigger: Trigger) {
        switch (status, trigger) {
        case (.available, .auto):
            if let sha = latestSHA, sha == d.string(forKey: "skippedUpdateSHA") { return }
            presentAvailable(allowSkip: true)
        case (.available, .menu):
            presentAvailable(allowSkip: false)
        case (.upToDate, .menu):
            alert(title: "已是最新版本", text: versionText)
        case (.failed(let msg), .menu):
            alert(title: "检查更新失败", text: msg)
        default:
            break
        }
    }

    func presentAvailable(allowSkip: Bool) {
        guard case .available(let n) = status else { return }
        let a = NSAlert()
        a.messageText = "工资进度有新版本"
        var lines = latestMessages.prefix(6).map { "• " + $0 }
        if latestMessages.count > 6 { lines.append("• …") }
        a.informativeText = "GitHub 上有 \(n) 个新提交：\n" + lines.joined(separator: "\n")
            + "\n\n当前：\(versionText)"
            + (canSelfUpdate ? "\n更新会重新编译安装（约 1 分钟），设置会保留。" : "\n找不到本机源码目录，请到 GitHub 下载最新代码手动安装。")
        a.addButton(withTitle: canSelfUpdate ? "立即更新" : "打开 GitHub")
        a.addButton(withTitle: "稍后")
        if allowSkip { a.addButton(withTitle: "跳过此版本") }
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn: performUpdate()
        case .alertThirdButtonReturn: d.set(latestSHA, forKey: "skippedUpdateSHA")
        default: break
        }
    }

    private func alert(title: String, text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    // MARK: 更新

    func performUpdate() {
        guard canSelfUpdate else {
            NSWorkspace.shared.open(Self.repoURL)
            return
        }
        guard !isBusy else { return }

        let fm = FileManager.default
        try? fm.createDirectory(at: Self.logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: Self.logURL.path, contents: nil)
        guard let log = try? FileHandle(forWritingTo: Self.logURL) else {
            status = .failed("无法写入更新日志")
            return
        }

        // install.sh 会结束当前 App 并启动新版本；bash 子进程不受影响，会继续跑完
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", """
            set -euo pipefail
            cd "$1"
            echo "== $(date) 开始更新 =="
            git pull --ff-only
            ./build.sh
            REBUILD=0 ./install.sh
            """, "update", sourceDir]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "")
        p.environment = env
        p.standardOutput = log
        p.standardError = log
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async {
                guard let self, proc.terminationStatus != 0 else { return }
                self.status = .failed("更新失败，详见日志")
                let a = NSAlert()
                a.messageText = "更新失败"
                a.informativeText = "可能是源码目录有本地修改或网络问题。\n日志：\(Self.logURL.path)\n\n也可以在终端手动执行：\ncd \"\(self.sourceDir)\" && git pull && ./install.sh"
                a.addButton(withTitle: "查看日志")
                a.addButton(withTitle: "好")
                NSApp.activate(ignoringOtherApps: true)
                if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(Self.logURL) }
            }
        }
        do {
            try p.run()
            status = .updating
        } catch {
            status = .failed("无法启动更新：\(error.localizedDescription)")
        }
    }

    private static func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: Date())
    }
}
