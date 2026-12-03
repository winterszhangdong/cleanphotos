import XCTest

final class CleanupQuotaRulesTests: XCTestCase {
    func testInitialLedgerHas200WelcomeQuota() {
        let ledger = CleanupQuotaLedger()
        let status = CleanupQuotaRules.status(of: ledger, todayKey: "2026-11-29", isUnlocked: false)
        XCTAssertEqual(status, .welcome(remaining: 200, total: 200))
        XCTAssertEqual(status.remainingCount, 200)
        XCTAssertEqual(ledger.totalOrganized, 0)
    }

    func testWelcomeExhaustionLocksSameDayAndUnlocksDailyNextDay() {
        var ledger = CleanupQuotaLedger()

        // 第 1 天用 150 张
        guard case .allowed(let afterDay1, let r1) = CleanupQuotaRules.consume(
            count: 150, from: ledger, todayKey: "2026-11-29", isUnlocked: false
        ) else {
            return XCTFail("expected allowed")
        }
        ledger = afterDay1
        XCTAssertEqual(r1, QuotaRefund(welcomeCount: 150, dailyCount: 0, dailyDateKey: nil))
        XCTAssertEqual(
            CleanupQuotaRules.status(of: ledger, todayKey: "2026-11-29", isUnlocked: false),
            .welcome(remaining: 50, total: 200)
        )

        // 第 2 天用完剩余 50 张，当天立即进入 welcomeExhaustedToday（剩余 0），不白送 15 张
        guard case .allowed(let afterDay2, _) = CleanupQuotaRules.consume(
            count: 50, from: ledger, todayKey: "2026-11-30", isUnlocked: false
        ) else {
            return XCTFail("expected allowed")
        }
        ledger = afterDay2
        XCTAssertEqual(ledger.totalOrganized, 200)
        let statusDay2 = CleanupQuotaRules.status(of: ledger, todayKey: "2026-11-30", isUnlocked: false)
        XCTAssertEqual(statusDay2, .welcomeExhaustedToday(dailyLimit: 15))
        XCTAssertEqual(statusDay2.remainingCount, 0)

        let blockedDay2 = CleanupQuotaRules.consume(
            count: 1, from: ledger, todayKey: "2026-11-30", isUnlocked: false
        )
        XCTAssertEqual(blockedDay2, .insufficient(needed: 1, remaining: 0, status: .welcomeExhaustedToday(dailyLimit: 15)))

        // 第 3 天恢复每日 15 张
        let statusDay3 = CleanupQuotaRules.status(of: ledger, todayKey: "2026-12-01", isUnlocked: false)
        XCTAssertEqual(statusDay3, .daily(remaining: 15, total: 15))
    }

    func testDailyQuotaResetsNextDayWithoutAccumulating() {
        var ledger = CleanupQuotaLedger(
            welcomeRemaining: 0,
            welcomeExhaustedDateKey: "2026-11-28",
            dailyDateKey: "2026-11-29",
            dailyUsed: 5,
            latestDateKey: "2026-11-29",
            totalOrganized: 205
        )

        // 即使前一天还剩 10 张，第二天仍只有 15 张，不叠加到 25 张
        let statusNextDay = CleanupQuotaRules.status(of: ledger, todayKey: "2026-11-30", isUnlocked: false)
        XCTAssertEqual(statusNextDay, .daily(remaining: 15, total: 15))

        guard case .allowed(let updated, let refund) = CleanupQuotaRules.consume(
            count: 15, from: ledger, todayKey: "2026-11-30", isUnlocked: false
        ) else {
            return XCTFail("expected allowed")
        }
        ledger = updated
        XCTAssertEqual(refund, QuotaRefund(welcomeCount: 0, dailyCount: 15, dailyDateKey: "2026-11-30"))
        XCTAssertEqual(CleanupQuotaRules.status(of: ledger, todayKey: "2026-11-30", isUnlocked: false), .daily(remaining: 0, total: 15))

        let blocked = CleanupQuotaRules.consume(count: 1, from: ledger, todayKey: "2026-11-30", isUnlocked: false)
        XCTAssertEqual(blocked, .insufficient(needed: 1, remaining: 0, status: .daily(remaining: 0, total: 15)))
    }

    func testBackwardClockDoesNotResetDailyQuota() {
        var ledger = CleanupQuotaLedger(
            welcomeRemaining: 0,
            welcomeExhaustedDateKey: "2026-11-28",
            dailyDateKey: "2026-11-30",
            dailyUsed: 15,
            latestDateKey: "2026-11-30",
            totalOrganized: 215
        )

        // 系统时间被回拨到更早日期时，仍保持最新日期的已用完状态
        XCTAssertEqual(
            CleanupQuotaRules.status(of: ledger, todayKey: "2026-11-29", isUnlocked: false),
            .daily(remaining: 0, total: 15)
        )
        XCTAssertEqual(
            CleanupQuotaRules.consume(count: 1, from: ledger, todayKey: "2026-11-29", isUnlocked: false),
            .insufficient(needed: 1, remaining: 0, status: .daily(remaining: 0, total: 15))
        )

        // 拨回真实新的一天后正常恢复 15 张
        ledger = CleanupQuotaRules.normalized(ledger, todayKey: "2026-12-01").ledger
        XCTAssertEqual(
            CleanupQuotaRules.status(of: ledger, todayKey: "2026-12-01", isUnlocked: false),
            .daily(remaining: 15, total: 15)
        )
    }

    func testBatchConsumeRejectsPartialShortageWithoutMutatingLedger() {
        let ledger = CleanupQuotaLedger(
            welcomeRemaining: 0,
            welcomeExhaustedDateKey: "2026-11-28",
            dailyDateKey: "2026-11-29",
            dailyUsed: 7,
            latestDateKey: "2026-11-29",
            totalOrganized: 207
        )

        // 剩余 8 张时批量选 12 张应整批拦截
        let rejected = CleanupQuotaRules.consume(count: 12, from: ledger, todayKey: "2026-11-29", isUnlocked: false)
        XCTAssertEqual(rejected, .insufficient(needed: 12, remaining: 8, status: .daily(remaining: 8, total: 15)))

        // 选 8 张则可整批通过
        guard case .allowed(let allowedLedger, _) = CleanupQuotaRules.consume(
            count: 8, from: ledger, todayKey: "2026-11-29", isUnlocked: false
        ) else {
            return XCTFail("expected allowed for exact remaining count")
        }
        XCTAssertEqual(allowedLedger.dailyUsed, 15)
        XCTAssertEqual(allowedLedger.totalOrganized, 215)
    }

    func testRefundRestoresWelcomeExhaustionAndDailyQuota() {
        // 1. 退还第 200 张首赠时，welcomeExhaustedDateKey 清空，当天可重新整理这 1 张
        let initial = CleanupQuotaLedger(welcomeRemaining: 1, totalOrganized: 199)
        guard case .allowed(let exhausted, let welcomeRefund) = CleanupQuotaRules.consume(
            count: 1, from: initial, todayKey: "2026-11-29", isUnlocked: false
        ) else {
            return XCTFail("expected allowed")
        }
        XCTAssertEqual(
            CleanupQuotaRules.status(of: exhausted, todayKey: "2026-11-29", isUnlocked: false),
            .welcomeExhaustedToday(dailyLimit: 15)
        )

        let restoredWelcome = CleanupQuotaRules.refund(welcomeRefund, to: exhausted, todayKey: "2026-11-29")
        XCTAssertEqual(restoredWelcome.welcomeRemaining, 1)
        XCTAssertNil(restoredWelcome.welcomeExhaustedDateKey)
        XCTAssertEqual(restoredWelcome.totalOrganized, 199)
        XCTAssertEqual(
            CleanupQuotaRules.status(of: restoredWelcome, todayKey: "2026-11-29", isUnlocked: false),
            .welcome(remaining: 1, total: 200)
        )

        // 2. 退还当天的每日额度 & 合并连续下滑退还
        let dailyStart = CleanupQuotaLedger(
            welcomeRemaining: 0,
            welcomeExhaustedDateKey: "2026-11-28",
            dailyDateKey: "2026-11-29",
            dailyUsed: 0,
            latestDateKey: "2026-11-29",
            totalOrganized: 200
        )
        guard case .allowed(let d1, let rd1) = CleanupQuotaRules.consume(
            count: 1, from: dailyStart, todayKey: "2026-11-29", isUnlocked: false
        ), case .allowed(let d2, let rd2) = CleanupQuotaRules.consume(
            count: 1, from: d1, todayKey: "2026-11-29", isUnlocked: false
        ) else {
            return XCTFail("expected allowed")
        }
        let merged = rd1.merged(with: rd2)
        XCTAssertEqual(merged, QuotaRefund(welcomeCount: 0, dailyCount: 2, dailyDateKey: "2026-11-29"))

        let afterDailyRefund = CleanupQuotaRules.refund(merged, to: d2, todayKey: "2026-11-29")
        XCTAssertEqual(afterDailyRefund.dailyUsed, 0)
        XCTAssertEqual(afterDailyRefund.totalOrganized, 200)

        // 3. 跨天后撤回前一天的每日额度，不误减新一天的 dailyUsed
        let nextDayStart = CleanupQuotaLedger(
            welcomeRemaining: 0,
            welcomeExhaustedDateKey: "2026-11-28",
            dailyDateKey: "2026-11-30",
            dailyUsed: 3,
            latestDateKey: "2026-11-30",
            totalOrganized: 218
        )
        let afterCrossDayRefund = CleanupQuotaRules.refund(merged, to: nextDayStart, todayKey: "2026-11-30")
        XCTAssertEqual(afterCrossDayRefund.dailyUsed, 3)
        XCTAssertEqual(afterCrossDayRefund.totalOrganized, 216)
    }

    func testUnlockedStatusAllowsUnlimitedAndTracksTotalOrganized() {
        let exhausted = CleanupQuotaLedger(
            welcomeRemaining: 0,
            welcomeExhaustedDateKey: "2026-11-29",
            dailyDateKey: "2026-11-29",
            dailyUsed: 15,
            latestDateKey: "2026-11-29",
            totalOrganized: 200
        )
        XCTAssertEqual(CleanupQuotaRules.status(of: exhausted, todayKey: "2026-11-29", isUnlocked: true), .unlimited)

        guard case .allowed(let updated, let refund) = CleanupQuotaRules.consume(
            count: 25, from: exhausted, todayKey: "2026-11-29", isUnlocked: true
        ) else {
            return XCTFail("expected unlimited consume")
        }
        XCTAssertEqual(refund, .none)
        XCTAssertEqual(updated.totalOrganized, 225)
    }

    func testLedgerCodableRoundTripAndDayKeyFormatting() throws {
        let original = CleanupQuotaLedger(
            schemaVersion: 1,
            welcomeRemaining: 42,
            welcomeExhaustedDateKey: nil,
            dailyDateKey: "2026-11-29",
            dailyUsed: 0,
            latestDateKey: "2026-11-29",
            totalOrganized: 158
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(CleanupQuotaLedger.self, from: data)
        XCTAssertEqual(decoded, original)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = cal.date(from: DateComponents(year: 2026, month: 3, day: 5, hour: 12))!
        XCTAssertEqual(CleanupQuotaRules.dayKey(for: date, calendar: cal), "2026-03-05")
    }
}

extension CleanupQuotaRulesTests {
    func testReviewFilingConsumesAndRefundsOneWhileUnfavoriteCostsNothing() {
        let day = "2026-12-03"
        let original = CleanupQuotaLedger()
        let count = CleanupQuotaRules.reviewCost(.filed)
        guard case .allowed(let charged, let refund) = CleanupQuotaRules.consume(
            count: count, from: original, todayKey: day, isUnlocked: false
        ) else { return XCTFail("Filing should be allowed") }
        XCTAssertEqual(charged.welcomeRemaining, original.welcomeRemaining - 1)
        XCTAssertEqual(charged.totalOrganized, 1)
        XCTAssertEqual(CleanupQuotaRules.refund(refund, to: charged, todayKey: day).welcomeRemaining, original.welcomeRemaining)
        XCTAssertEqual(CleanupQuotaRules.reviewCost(.unfavorited), 0)
    }
}
