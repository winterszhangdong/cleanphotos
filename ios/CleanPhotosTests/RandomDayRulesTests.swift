import Foundation
import XCTest

private struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed == 0 ? 1 : seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

final class RandomDayRulesTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func dayKey(_ d: Date) -> String {
        DayKeyRule.key(d, calendar: cal)
    }

    func testBuildCandidatesSortsChronologicallyAndIncludesAllItems() {
        let d = date(2023, 10, 3, 20)
        let dEarly = date(2023, 10, 3, 8)
        let dMid = date(2023, 10, 3, 14)
        let shotMorning = date(2023, 10, 3, 9)

        let inputs = [
            RandomDayPhotoInput(id: "p_evening", dayKey: dayKey(d), date: d, isUnseen: true, isVideo: false, isScreenshot: false, isChat: false),
            RandomDayPhotoInput(id: "p_shot", dayKey: dayKey(d), date: shotMorning, isUnseen: true, isVideo: false, isScreenshot: true, isChat: false),
            RandomDayPhotoInput(id: "p_video", dayKey: dayKey(d), date: dMid, isUnseen: false, isVideo: true, isScreenshot: false, isChat: false),
            RandomDayPhotoInput(id: "p_morning", dayKey: dayKey(d), date: dEarly, isUnseen: true, isVideo: false, isScreenshot: false, isChat: false),
            RandomDayPhotoInput(id: "unknown", dayKey: DayKeyRule.unknown, date: .distantPast, isUnseen: true, isVideo: false, isScreenshot: false, isChat: false),
        ]

        let candidates = RandomDayRules.buildCandidates(from: inputs)
        XCTAssertEqual(candidates.count, 1)
        let c = candidates[0]
        XCTAssertEqual(c.orderedPhotoIds, ["p_morning", "p_shot", "p_video", "p_evening"])
        XCTAssertEqual(c.coverPhotoIds, ["p_morning", "p_video", "p_evening"], "封皮应跳过截图，挑早/午/晚 3 张实拍")
        XCTAssertEqual(c.glowPhotoId, "p_video")
        XCTAssertEqual(c.totalCount, 4)
        XCTAssertEqual(c.videoCount, 1)
        XCTAssertEqual(c.screenshotCount, 1)
        XCTAssertEqual(c.realPhotoCount, 3)
        XCTAssertEqual(c.unseenCount, 3)
    }

    func testPickNextRespectsTiersAndExclusions() {
        let today = date(2026, 11, 26, 12)
        // Gold day: >14 days old, 6 real photos, unseen
        let goldDate = date(2023, 5, 1)
        let goldItems = (0..<6).map {
            RandomDayPhotoInput(id: "g\($0)", dayKey: "2023-05-01", date: goldDate.addingTimeInterval(Double($0) * 60), isUnseen: true, isVideo: false, isScreenshot: false, isChat: false)
        }
        // Recent small screenshot-only day: tier 3
        let shotDate = date(2026, 11, 25)
        let shotItems = [
            RandomDayPhotoInput(id: "s0", dayKey: "2026-11-25", date: shotDate, isUnseen: true, isVideo: false, isScreenshot: true, isChat: false),
        ]
        // Good unseen day with 2 photos (<5): tier 2
        let twoDate = date(2025, 4, 2)
        let twoItems = (0..<2).map {
            RandomDayPhotoInput(id: "t\($0)", dayKey: "2025-04-02", date: twoDate.addingTimeInterval(Double($0) * 60), isUnseen: true, isVideo: false, isScreenshot: false, isChat: false)
        }

        let candidates = RandomDayRules.buildCandidates(from: goldItems + shotItems + twoItems)
        var rng = SeededRNG(seed: 42)

        let first = RandomDayRules.pickNext(from: candidates, excluding: [], lastDayKey: nil, today: today, calendar: cal, using: &rng)
        XCTAssertEqual(first?.dayKey, "2023-05-01")

        let second = RandomDayRules.pickNext(from: candidates, excluding: ["2023-05-01"], lastDayKey: "2023-05-01", today: today, calendar: cal, using: &rng)
        XCTAssertEqual(second?.dayKey, "2025-04-02")

        let third = RandomDayRules.pickNext(from: candidates, excluding: ["2023-05-01", "2025-04-02"], lastDayKey: "2025-04-02", today: today, calendar: cal, using: &rng)
        XCTAssertEqual(third?.dayKey, "2026-11-25")

        // When all excluded, wraps around avoiding lastDayKey
        let wrapped = RandomDayRules.pickNext(from: candidates, excluding: ["2023-05-01", "2025-04-02", "2026-11-25"], lastDayKey: "2026-11-25", today: today, calendar: cal, using: &rng)
        XCTAssertNotNil(wrapped)
        XCTAssertNotEqual(wrapped?.dayKey, "2026-11-25")
    }

    func testRelativeAgeFormatting() {
        let today = date(2026, 11, 26)
        XCTAssertEqual(RandomDayRules.relativeAge(from: date(2023, 10, 3), to: today, chinese: true, calendar: cal), "3 年前")
        XCTAssertEqual(RandomDayRules.relativeAge(from: date(2023, 10, 3), to: today, chinese: false, calendar: cal), "3 yrs ago")
        XCTAssertEqual(RandomDayRules.relativeAge(from: date(2025, 11, 20), to: today, chinese: false, calendar: cal), "1 yr ago")
        XCTAssertEqual(RandomDayRules.relativeAge(from: date(2026, 8, 10), to: today, chinese: true, calendar: cal), "3 个月前")
        XCTAssertEqual(RandomDayRules.relativeAge(from: date(2026, 11, 25), to: today, chinese: true, calendar: cal), "昨天")
        XCTAssertEqual(RandomDayRules.relativeAge(from: date(2026, 11, 25), to: today, chinese: false, calendar: cal), "Yesterday")
        XCTAssertEqual(RandomDayRules.relativeAge(from: date(2026, 11, 20), to: today, chinese: true, calendar: cal), "6 天前")
        XCTAssertEqual(RandomDayRules.relativeAge(from: today, to: today, chinese: true, calendar: cal), "今天")
    }

    func testBrowseStackSupportsBackForwardResetAndPlaceUpdate() {
        struct Entry: Equatable {
            let key: String
            var place: String?
        }

        var stack = RandomDayBrowseStack<Entry>()
        XCTAssertNil(stack.current)
        XCTAssertFalse(stack.canGoBack)
        XCTAssertFalse(stack.canGoForward)
        XCTAssertNil(stack.stepBack())
        XCTAssertNil(stack.stepForward())

        stack.reset(with: Entry(key: "A", place: nil))
        XCTAssertEqual(stack.current, Entry(key: "A", place: nil))
        XCTAssertFalse(stack.canGoBack)
        XCTAssertFalse(stack.canGoForward)

        stack.push(Entry(key: "B", place: nil))
        stack.push(Entry(key: "C", place: "厦门"))
        XCTAssertTrue(stack.canGoBack)
        XCTAssertFalse(stack.canGoForward)

        stack.updateFirst(where: { $0.key == "A" }) { $0.place = "北京" }

        XCTAssertEqual(stack.stepBack()?.key, "B")
        XCTAssertTrue(stack.canGoBack)
        XCTAssertTrue(stack.canGoForward)

        let backToA = stack.stepBack()
        XCTAssertEqual(backToA, Entry(key: "A", place: "北京"))
        XCTAssertFalse(stack.canGoBack)
        XCTAssertTrue(stack.canGoForward)
        XCTAssertNil(stack.stepBack())

        XCTAssertEqual(stack.stepForward()?.key, "B")
        XCTAssertEqual(stack.stepForward(), Entry(key: "C", place: "厦门"))
        XCTAssertFalse(stack.canGoForward)
        XCTAssertNil(stack.stepForward())

        // 从中间节点推入新日子会截断之后的前进分支
        XCTAssertEqual(stack.stepBack()?.key, "B")
        stack.push(Entry(key: "D", place: nil))
        XCTAssertEqual(stack.items.map(\.key), ["A", "B", "D"])
        XCTAssertFalse(stack.canGoForward)

        // 新一轮重置浏览栈
        stack.reset(with: Entry(key: "E", place: nil))
        XCTAssertEqual(stack.items.map(\.key), ["E"])
        XCTAssertFalse(stack.canGoBack)
        XCTAssertFalse(stack.canGoForward)
    }

    func testShouldShowInviteThresholdAndSeenFlag() {
        XCTAssertFalse(RandomDayRules.shouldShowInvite(hasSeenInvite: true, candidateCount: 10, totalPhotoCount: 100))
        XCTAssertFalse(RandomDayRules.shouldShowInvite(hasSeenInvite: false, candidateCount: 1, totalPhotoCount: 20))
        XCTAssertFalse(RandomDayRules.shouldShowInvite(hasSeenInvite: false, candidateCount: 2, totalPhotoCount: 5))
        XCTAssertTrue(RandomDayRules.shouldShowInvite(hasSeenInvite: false, candidateCount: 2, totalPhotoCount: 6))
    }
}
