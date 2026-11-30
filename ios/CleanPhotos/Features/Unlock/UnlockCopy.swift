import Foundation

enum UnlockCopy {
    static func menuLabel(isUnlocked: Bool, chinese: Bool) -> String {
        if isUnlocked {
            return chinese ? "完整版" : "Full version"
        }
        return chinese ? "解锁完整版" : "Full version"
    }

    static func menuTrailing(status: QuotaStatus, chinese: Bool) -> String {
        switch status {
        case .unlimited:
            return chinese ? "已解锁" : "Unlocked"
        case .welcome(let remaining, _):
            return chinese ? "余 \(remaining)" : "\(remaining) left"
        case .welcomeExhaustedToday:
            return chinese ? "今日 0" : "0 today"
        case .daily(let remaining, _):
            return chinese ? "今日 \(remaining)" : "\(remaining) today"
        }
    }

    static func eyebrow(isUnlocked: Bool, chinese: Bool) -> String {
        if isUnlocked {
            return chinese ? "理照 · 完整版" : "CLEANPHOTOS · FULL"
        }
        return chinese ? "理照" : "CLEANPHOTOS"
    }

    static func title(status: QuotaStatus, reason: UnlockSheetReason, chinese: Bool) -> String {
        if case .unlimited = status {
            return chinese ? "已解锁完整版" : "Full version unlocked"
        }
        switch reason {
        case .manual:
            return chinese ? "解锁完整版" : "Unlock Full Version"
        case .quotaReached(let needed):
            switch status {
            case .welcome(let remaining, _):
                return chinese ? "本次需要 \(needed) 张，还剩 \(remaining) 张" : "\(needed) needed, \(remaining) left"
            case .welcomeExhaustedToday:
                return chinese ? "\(CleanupQuotaRules.welcomeLimit) 张体验已用完" : "\(CleanupQuotaRules.welcomeLimit)-photo trial complete"
            case .daily(let remaining, _) where remaining > 0:
                return chinese ? "今日还剩 \(remaining) 张额度" : "\(remaining) left today"
            case .daily(_, let dailyLimit):
                return chinese ? "今日 \(dailyLimit) 张免费额度已用完" : "Today's \(dailyLimit) free cleanups used"
            case .unlimited:
                return chinese ? "已解锁完整版" : "Full version unlocked"
            }
        }
    }

    static func body(status: QuotaStatus, reason: UnlockSheetReason, chinese: Bool) -> String {
        let daily = CleanupQuotaRules.dailyLimit
        switch status {
        case .unlimited:
            return chinese
                ? "永久无限整理，无订阅、无账号。"
                : "Unlimited cleanup forever. No subscription or account."
        case .welcome(let remaining, let total):
            if case .quotaReached = reason {
                return chinese
                    ? "体验还剩 \(remaining) 张，一次买断即可永久无限整理。"
                    : "\(remaining) starter cleanups left. Unlock once for unlimited cleanup."
            }
            return chinese
                ? "体验还剩 \(remaining) / \(total) 张，之后每日免费 \(daily) 张。一次买断，无订阅。"
                : "\(remaining) of \(total) starter cleanups left, then \(daily) free daily. One-time unlock, no subscription."
        case .welcomeExhaustedToday(let dailyLimit):
            return chinese
                ? "明天起每日免费 \(dailyLimit) 张，或一次买断永久无限整理。"
                : "\(dailyLimit) free cleanups daily starting tomorrow, or unlock once forever."
        case .daily(let remaining, let dailyLimit):
            if remaining > 0, case .quotaReached = reason {
                return chinese
                    ? "今日还剩 \(remaining) 张，一次买断即可永久无限整理。"
                    : "\(remaining) left today. Unlock once for unlimited cleanup."
            }
            if remaining > 0 {
                return chinese
                    ? "今日还剩 \(remaining) / \(dailyLimit) 张。一次买断，无订阅。"
                    : "\(remaining) of \(dailyLimit) left today. One-time unlock, no subscription."
            }
            return chinese
                ? "明天恢复 \(dailyLimit) 张免费额度，或一次买断永久无限整理。"
                : "Resets to \(dailyLimit) free tomorrow, or unlock once forever."
        }
    }

    static func sortedLabel(chinese: Bool) -> String {
        chinese ? "已整理" : "Sorted"
    }

    static func sortedUnit(count: Int, chinese: Bool) -> String {
        if chinese { return "张" }
        return count == 1 ? "photo" : "photos"
    }

    static func freedLabel(chinese: Bool) -> String {
        chinese ? "已释放" : "Freed"
    }

    static func readyToFreeLabel(chinese: Bool) -> String {
        chinese ? "垃圾桶待释放" : "Ready to free"
    }

    static func primaryCTA(isUnlocked: Bool, displayPrice: String?, chinese: Bool) -> String {
        if isUnlocked {
            return chinese ? "好" : "Done"
        }
        if let displayPrice {
            return chinese ? "买断解锁 \(displayPrice)" : "Unlock · \(displayPrice)"
        }
        return chinese ? "买断解锁" : "Unlock"
    }

    static func restoreButton(chinese: Bool) -> String {
        chinese ? "恢复购买" : "Restore purchases"
    }

    static func closeAccessibilityLabel(chinese: Bool) -> String {
        chinese ? "关闭" : "Close"
    }

    static func notice(_ kind: UnlockNoticeKind, chinese: Bool) -> String {
        switch kind {
        case .productUnavailable:
            return chinese ? "暂时无法获取商品信息，请稍后再试" : "Unable to load purchase info. Please try again shortly."
        case .unverified:
            return chinese ? "购买凭证未通过验证，请在系统账户里核对订单" : "Purchase couldn't be verified. Check your Apple Account receipts."
        case .pending:
            return chinese ? "购买正在等待确认，通过后将自动解锁" : "Purchase is pending approval and will unlock once approved."
        case .purchaseFailed:
            return chinese ? "未能完成购买，请稍后再试" : "Purchase didn't complete. Please try again."
        case .restoreFailed:
            return chinese ? "暂时无法连接 App Store 恢复购买" : "Couldn't reach the App Store to restore purchases."
        case .nothingToRestore:
            return chinese ? "未找到可恢复的买断记录" : "No prior purchase found for this Apple Account."
        }
    }

    static func toast(_ kind: UnlockToastKind, chinese: Bool) -> String {
        switch kind {
        case .purchased:
            return chinese ? "已解锁完整版" : "Full version unlocked"
        case .restored:
            return chinese ? "已恢复完整版购买" : "Purchase restored"
        }
    }
}
