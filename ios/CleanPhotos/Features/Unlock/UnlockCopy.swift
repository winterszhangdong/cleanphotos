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
        return chinese ? "理照 · 一次性买断" : "CLEANPHOTOS · ONE-TIME UNLOCK"
    }

    static func title(status: QuotaStatus, reason: UnlockSheetReason, chinese: Bool) -> String {
        if case .unlimited = status {
            return chinese ? "已解锁全部整理额度" : "Unlimited cleanup unlocked"
        }
        switch reason {
        case .manual:
            return chinese ? "一次买断，永久无限整理" : "One-time unlock, forever"
        case .quotaReached(let needed):
            switch status {
            case .welcome(let remaining, _):
                return chinese ? "本次需要 \(needed) 张，仅剩 \(remaining) 张" : "\(needed) needed, \(remaining) left"
            case .welcomeExhaustedToday:
                return chinese ? "\(CleanupQuotaRules.welcomeLimit) 张免费体验已用完" : "\(CleanupQuotaRules.welcomeLimit)-photo trial complete"
            case .daily(let remaining, let dailyLimit) where remaining > 0:
                return chinese ? "今日还剩 \(remaining) 张免费额度" : "\(remaining) of \(dailyLimit) left today"
            case .daily(_, let dailyLimit):
                return chinese ? "今日 \(dailyLimit) 张免费额度已用完" : "Today's \(dailyLimit) free cleanups used"
            case .unlimited:
                return chinese ? "已解锁全部整理额度" : "Unlimited cleanup unlocked"
            }
        }
    }

    static func body(status: QuotaStatus, reason: UnlockSheetReason, chinese: Bool) -> String {
        let daily = CleanupQuotaRules.dailyLimit
        switch status {
        case .unlimited:
            return chinese
                ? "你可以随时无限整理照片与视频，没有订阅，也无需注册账号。"
                : "Organize as many photos and videos as you like, with no subscription or account."
        case .welcome(let remaining, let total):
            if case .quotaReached(let needed) = reason {
                return chinese
                    ? "这批多选需要 \(needed) 张额度，当前体验还剩 \(remaining) 张（可减少几张再试）。一次买断即可永久解除上限，无订阅、无账号。"
                    : "This batch needs \(needed) cleanups and \(remaining) of your \(total) starter cleanups remain. Unlock once for unlimited cleanup forever—no subscription, no account."
            }
            return chinese
                ? "新手体验还剩 \(remaining) / \(total) 张，之后每天免费 \(daily) 张。一次买断即可永久无限整理，无订阅、无账号。"
                : "You have \(remaining) of \(total) starter cleanups left, then \(daily) free each day starting tomorrow. Unlock once for unlimited cleanup forever—no subscription, no account."
        case .welcomeExhaustedToday(let dailyLimit):
            return chinese
                ? "明天起每天仍可免费整理 \(dailyLimit) 张（不累计）；一次买断即可立即无限整理，无订阅、无账号。"
                : "Starting tomorrow you still get \(dailyLimit) free cleanups each day (non-accumulating), or unlock once to keep going without limits. No subscription, no account."
        case .daily(let remaining, let dailyLimit):
            if remaining > 0, case .quotaReached(let needed) = reason {
                return chinese
                    ? "这批多选需要 \(needed) 张额度，今日还剩 \(remaining) 张（可减少几张再试）。一次买断即可随时无限整理，无订阅、无账号。"
                    : "This batch needs \(needed) cleanups and \(remaining) remain today. Unlock once for unlimited cleanup anytime—no subscription, no account."
            }
            if remaining > 0 {
                return chinese
                    ? "今日还可免费整理 \(remaining) / \(dailyLimit) 张（不累计）。一次买断即可永久解除每日上限，一口气理完整个相册。"
                    : "\(remaining) of \(dailyLimit) free cleanups left today. Unlock once to remove the daily limit forever and clean at your own pace."
            }
            return chinese
                ? "明天将恢复 \(dailyLimit) 张免费额度（不累计）；一次买断即可立即无限整理，无订阅、无账号。"
                : "Your \(dailyLimit) free cleanups reset tomorrow, or unlock once to remove the daily limit and clean as much as you want. No subscription, no account."
        }
    }

    static func reassurance(chinese: Bool) -> String {
        chinese
            ? "垃圾桶与收藏里的照片随时免费恢复、清空和整理，绝不锁定。"
            : "Photos already in Trash or Favorites always stay free to view, restore, empty, and file."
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
            return chinese ? "一次性买断 \(displayPrice)" : "Unlock once · \(displayPrice)"
        }
        return chinese ? "一次性买断完整版" : "Unlock full version"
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
