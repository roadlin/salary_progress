import Foundation

enum WorkStatus {
    case dayOff, before, working, lunch, after
}

struct Snapshot {
    var todayEarned: Double
    var todayProgress: Double
    var monthEarned: Double
    var monthProgress: Double
    var daily: Double
    var hourly: Double
    var perSecond: Double
    var status: WorkStatus
    /// 距离下一个状态切换的秒数（上班/午休结束/下班）
    var secondsToNext: Double
    var workdayIndex: Int
    var workdaysTotal: Int
    var configValid: Bool
    var workedSeconds: Double
    var effectiveSeconds: Double
    var earlyToday: Bool
    var todayEndMinutes: Int
}

enum Calculator {
    private static func overlap(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        max(0, min(b, d) - max(a, c))
    }

    static func compute(_ s: SalaryStore, now: Date) -> Snapshot {
        let cal = Calendar.current
        let sec = now.timeIntervalSince(cal.startOfDay(for: now))

        let todayEnd = s.endMinutes(for: now)
        let start = Double(s.startMinutes * 60)
        let end = Double(todayEnd.minutes * 60)
        let ls = Double(s.lunchStartMinutes * 60)
        let le = Double(s.lunchEndMinutes * 60)
        let lunchOn = s.lunchEnabled && le > ls
        let configValid = end > start

        // 每天有效工作秒数（扣除午休）
        let span = max(0, end - start)
        let lunchLen = lunchOn ? overlap(start, end, ls, le) : 0
        let effective = max(1, span - lunchLen)

        // 今天已工作秒数
        let clamped = min(max(sec, start), end)
        let worked = max(0, (clamped - start) - (lunchOn ? overlap(start, clamped, ls, le) : 0))

        // 本月工作日统计
        let wd = Set(s.workdays)
        let comps = cal.dateComponents([.year, .month, .day], from: now)
        let today = comps.day ?? 1
        var total = 0, before = 0
        for day in cal.range(of: .day, in: .month, for: now) ?? 1..<29 {
            var c = comps
            c.day = day
            guard let date = cal.date(from: c) else { continue }
            if wd.contains(cal.component(.weekday, from: date)) {
                total += 1
                if day < today { before += 1 }
            }
        }
        let isWorkday = wd.contains(cal.component(.weekday, from: now))

        let days = s.dayMode == 0 ? Double(max(total, 1)) : max(s.fixedDays, 1)
        let daily = s.monthlySalary / days
        let perSecond = daily / effective
        let todayProgress = (isWorkday && configValid) ? min(1, worked / effective) : 0
        let todayEarned = daily * todayProgress
        let monthEarned = min(s.monthlySalary, Double(before) * daily + todayEarned)
        let monthProgress = s.monthlySalary > 0 ? monthEarned / s.monthlySalary : 0

        var status: WorkStatus
        var toNext: Double = 0
        if !isWorkday {
            status = .dayOff
        } else if sec < start {
            status = .before; toNext = start - sec
        } else if sec >= end {
            status = .after
        } else if lunchOn && sec >= ls && sec < le {
            status = .lunch; toNext = le - sec
        } else {
            status = .working; toNext = end - sec
        }

        return Snapshot(
            todayEarned: todayEarned,
            todayProgress: todayProgress,
            monthEarned: monthEarned,
            monthProgress: monthProgress,
            daily: daily,
            hourly: daily / (effective / 3600),
            perSecond: perSecond,
            status: status,
            secondsToNext: toNext,
            workdayIndex: isWorkday ? before + 1 : before,
            workdaysTotal: total,
            configValid: configValid,
            workedSeconds: (isWorkday && configValid) ? worked : 0,
            effectiveSeconds: effective,
            earlyToday: isWorkday && todayEnd.adjusted && todayEnd.minutes < s.endMinutes,
            todayEndMinutes: todayEnd.minutes
        )
    }
}

enum Fmt {
    private static var cache: [Int: NumberFormatter] = [:]

    static func money(_ v: Double, _ symbol: String, _ digits: Int) -> String {
        let f: NumberFormatter
        if let c = cache[digits] { f = c } else {
            f = NumberFormatter()
            f.numberStyle = .decimal
            f.usesGroupingSeparator = true
            f.minimumFractionDigits = digits
            f.maximumFractionDigits = digits
            cache[digits] = f
        }
        return symbol + (f.string(from: NSNumber(value: v)) ?? "0")
    }

    static func percent(_ p: Double, _ digits: Int = 2) -> String {
        String(format: "%.\(digits)f%%", p * 100)
    }

    static func hms(_ s: Double) -> String {
        let t = Int(s.rounded(.up))
        return String(format: "%02d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60)
    }
}
