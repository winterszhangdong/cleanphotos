import Foundation

/// iOS 免费整理额度账本（Keychain 持久化，卸载重装后保留）。
struct CleanupQuotaLedger: Codable, Equatable, Sendable {
    var schemaVersion: Int = 1
    /// 首次安装赠送额度剩余张数（满额 200）。
    var welcomeRemaining: Int = CleanupQuotaRules.welcomeLimit
    /// 首赠用完当天的本地日期键（yyyy-MM-dd）；当天内剩余保持为 0，次日起每日 15 张。
    var welcomeExhaustedDateKey: String? = nil
    /// 当前记录对应的每日额度日期键（yyyy-MM-dd）。
    var dailyDateKey: String? = nil
    /// 当日已使用的每日免费额度张数。
    var dailyUsed: Int = 0
    /// 见过的最新本地日期键（yyyy-MM-dd），防止通过回拨系统时间重复领取每日额度。
    var latestDateKey: String? = nil
    /// 累计净整理张数（收藏或移入垃圾桶时增加，撤回时减回），用于买断页战绩展示。
    var totalOrganized: Int = 0
}

/// 随撤回胶囊保存的额度退还凭证。
struct QuotaRefund: Equatable, Sendable {
    var welcomeCount: Int = 0
    var dailyCount: Int = 0
    var dailyDateKey: String? = nil

    static let none = QuotaRefund()

    var totalCount: Int { welcomeCount + dailyCount }

    /// 合并连续操作（例如相似对比页连续下滑合并在同一条撤回胶囊里）。
    func merged(with other: QuotaRefund) -> QuotaRefund {
        let mergedWelcome = welcomeCount + other.welcomeCount
        switch (dailyDateKey, other.dailyDateKey) {
        case (nil, nil):
            return QuotaRefund(welcomeCount: mergedWelcome, dailyCount: 0, dailyDateKey: nil)
        case (let lhs?, nil):
            return QuotaRefund(welcomeCount: mergedWelcome, dailyCount: dailyCount + other.dailyCount, dailyDateKey: lhs)
        case (nil, let rhs?):
            return QuotaRefund(welcomeCount: mergedWelcome, dailyCount: dailyCount + other.dailyCount, dailyDateKey: rhs)
        case (let lhs?, let rhs?) where lhs == rhs:
            return QuotaRefund(welcomeCount: mergedWelcome, dailyCount: dailyCount + other.dailyCount, dailyDateKey: lhs)
        case (let lhs?, let rhs?):
            // 跨零点 4 秒窗口内保留较新日期的当日计数，避免跨日错减。
            if rhs >= lhs {
                return QuotaRefund(welcomeCount: mergedWelcome, dailyCount: other.dailyCount, dailyDateKey: rhs)
            } else {
                return QuotaRefund(welcomeCount: mergedWelcome, dailyCount: dailyCount, dailyDateKey: lhs)
            }
        }
    }
}

/// 当前面向界面展示的额度状态。
enum QuotaStatus: Equatable, Sendable {
    case unlimited
    case welcome(remaining: Int, total: Int)
    case welcomeExhaustedToday(dailyLimit: Int)
    case daily(remaining: Int, total: Int)

    var remainingCount: Int? {
        switch self {
        case .unlimited:
            return nil
        case .welcome(let remaining, _):
            return remaining
        case .welcomeExhaustedToday:
            return 0
        case .daily(let remaining, _):
            return remaining
        }
    }
}

/// 尝试扣减整理额度时的结果。
enum QuotaConsumeOutcome: Equatable, Sendable {
    case allowed(ledger: CleanupQuotaLedger, refund: QuotaRefund)
    case insufficient(needed: Int, remaining: Int, status: QuotaStatus)
}

/// iOS「温和 B」免费额度与买断判定纯函数。
enum CleanupQuotaRules {
    static func reviewCost(_ outcome: ReviewOutcome) -> Int {
        outcome == .unfavorited ? 0 : 1
    }

    static let welcomeLimit = 200
    static let dailyLimit = 15

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let y = max(0, c.year ?? 0)
        let m = max(0, c.month ?? 0)
        let d = max(0, c.day ?? 0)
        let yStr = y >= 1000 ? "\(y)" : (y >= 100 ? "0\(y)" : (y >= 10 ? "00\(y)" : "000\(y)"))
        let mStr = m < 10 ? "0\(m)" : "\(m)"
        let dStr = d < 10 ? "0\(d)" : "\(d)"
        return "\(yStr)-\(mStr)-\(dStr)"
    }

    static func normalized(_ ledger: CleanupQuotaLedger, todayKey: String) -> (ledger: CleanupQuotaLedger, effectiveDateKey: String) {
        var next = ledger
        next.welcomeRemaining = min(welcomeLimit, max(0, next.welcomeRemaining))
        next.dailyUsed = max(0, next.dailyUsed)
        next.totalOrganized = max(0, next.totalOrganized)

        let effectiveDateKey: String
        if let latest = next.latestDateKey, todayKey < latest {
            // 系统时间被手动回拨时继续沿用已知最新日期，防止重置当日额度。
            effectiveDateKey = latest
        } else {
            effectiveDateKey = todayKey
            next.latestDateKey = todayKey
        }

        if next.dailyDateKey != effectiveDateKey {
            next.dailyDateKey = effectiveDateKey
            next.dailyUsed = 0
        }
        return (next, effectiveDateKey)
    }

    static func status(of ledger: CleanupQuotaLedger, todayKey: String, isUnlocked: Bool) -> QuotaStatus {
        if isUnlocked { return .unlimited }
        let (norm, eff) = normalized(ledger, todayKey: todayKey)
        if norm.welcomeRemaining > 0 {
            return .welcome(remaining: norm.welcomeRemaining, total: welcomeLimit)
        }
        if norm.welcomeExhaustedDateKey == eff {
            return .welcomeExhaustedToday(dailyLimit: dailyLimit)
        }
        return .daily(remaining: max(0, dailyLimit - norm.dailyUsed), total: dailyLimit)
    }

    static func consume(
        count: Int,
        from ledger: CleanupQuotaLedger,
        todayKey: String,
        isUnlocked: Bool
    ) -> QuotaConsumeOutcome {
        guard count > 0 else {
            return .allowed(ledger: ledger, refund: .none)
        }
        if isUnlocked {
            var next = ledger
            next.totalOrganized = max(0, next.totalOrganized) + count
            return .allowed(ledger: next, refund: .none)
        }

        var (norm, eff) = normalized(ledger, todayKey: todayKey)
        let currentStatus = status(of: norm, todayKey: eff, isUnlocked: false)

        switch currentStatus {
        case .welcome(let remaining, _):
            guard count <= remaining else {
                return .insufficient(needed: count, remaining: remaining, status: currentStatus)
            }
            norm.welcomeRemaining = remaining - count
            if norm.welcomeRemaining == 0 {
                norm.welcomeExhaustedDateKey = eff
            }
            norm.totalOrganized += count
            return .allowed(
                ledger: norm,
                refund: QuotaRefund(welcomeCount: count, dailyCount: 0, dailyDateKey: nil)
            )

        case .welcomeExhaustedToday:
            return .insufficient(needed: count, remaining: 0, status: currentStatus)

        case .daily(let remaining, _):
            guard count <= remaining else {
                return .insufficient(needed: count, remaining: remaining, status: currentStatus)
            }
            norm.dailyUsed += count
            norm.totalOrganized += count
            return .allowed(
                ledger: norm,
                refund: QuotaRefund(welcomeCount: 0, dailyCount: count, dailyDateKey: eff)
            )

        case .unlimited:
            return .allowed(ledger: norm, refund: .none)
        }
    }

    static func refund(_ refund: QuotaRefund, to ledger: CleanupQuotaLedger, todayKey: String) -> CleanupQuotaLedger {
        guard refund.totalCount > 0 else { return ledger }
        var (norm, eff) = normalized(ledger, todayKey: todayKey)

        if refund.welcomeCount > 0 {
            norm.welcomeRemaining = min(welcomeLimit, norm.welcomeRemaining + refund.welcomeCount)
            if norm.welcomeRemaining > 0 {
                norm.welcomeExhaustedDateKey = nil
            }
        }
        if refund.dailyCount > 0, refund.dailyDateKey == eff {
            norm.dailyUsed = max(0, norm.dailyUsed - refund.dailyCount)
        }
        norm.totalOrganized = max(0, norm.totalOrganized - refund.totalCount)
        return norm
    }
}
