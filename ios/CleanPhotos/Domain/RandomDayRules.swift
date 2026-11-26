import Foundation

/// 供「随机一天」候选构建的纯输入结构（无 PhotoKit 依赖，可单测）。
struct RandomDayPhotoInput: Sendable {
    let id: String
    let dayKey: String
    let date: Date
    let isUnseen: Bool
    let isVideo: Bool
    let isScreenshot: Bool
    let isChat: Bool
}

/// 候选的一天（已按拍摄时间正序排好；含封面 3 格与构成统计）。
struct RandomDayCandidate: Equatable, Hashable, Sendable {
    let dayKey: String
    let date: Date
    /// 当天全部可见项 id（时间正序，从早到晚；同时间戳按 id 稳定排序）。
    let orderedPhotoIds: [String]
    /// 封皮 35mm 胶片条展示的最多 3 张照片（优先挑非截图/聊天图的实拍早/午/晚）。
    let coverPhotoIds: [String]
    /// 封皮暗房环境光种子图（优先中间一格）。
    let glowPhotoId: String?
    let totalCount: Int
    let videoCount: Int
    let screenshotCount: Int
    let chatCount: Int
    let realPhotoCount: Int
    let unseenCount: Int
}

/// 随机一天抽签与封皮纯逻辑（无 UI / PhotoKit 依赖，逐条对齐 Android 交接设计）。
enum RandomDayRules {
    static let idealMinCount = 5
    static let idealMaxCount = 40
    static let memoryMinDaysAgo = 14
    static let inviteMinDays = 2
    static let inviteMinPhotos = 6

    static func shouldShowInvite(hasSeenInvite: Bool, candidateCount: Int, totalPhotoCount: Int) -> Bool {
        !hasSeenInvite && candidateCount >= inviteMinDays && totalPhotoCount >= inviteMinPhotos
    }

    /// 将平铺照片按日分组，过滤掉未知日期，组内按时间正序排列。
    static func buildCandidates(from items: [RandomDayPhotoInput]) -> [RandomDayCandidate] {
        var grouped: [String: [RandomDayPhotoInput]] = [:]
        for item in items where item.dayKey != DayKeyRule.unknown {
            grouped[item.dayKey, default: []].append(item)
        }
        var candidates: [RandomDayCandidate] = []
        candidates.reserveCapacity(grouped.count)

        for (dayKey, rawDayItems) in grouped {
            let sorted = rawDayItems.sorted { lhs, rhs in
                if lhs.date != rhs.date { return lhs.date < rhs.date }
                return lhs.id < rhs.id
            }
            guard let first = sorted.first else { continue }
            var videoCount = 0
            var screenshotCount = 0
            var chatCount = 0
            var realPhotoCount = 0
            var unseenCount = 0
            var isNoise: [Bool] = []
            isNoise.reserveCapacity(sorted.count)

            for item in sorted {
                if item.isVideo { videoCount += 1 }
                if item.isScreenshot { screenshotCount += 1 }
                if item.isChat { chatCount += 1 }
                if item.isUnseen { unseenCount += 1 }
                let noise = item.isScreenshot || item.isChat
                isNoise.append(noise)
                if !noise { realPhotoCount += 1 }
            }

            let coverIndices = pickCoverFrameIndices(isNoise: isNoise)
            let coverIds = coverIndices.map { sorted[$0].id }
            let glowId = coverIds.count >= 2 ? coverIds[1] : coverIds.first

            candidates.append(RandomDayCandidate(
                dayKey: dayKey,
                date: first.date,
                orderedPhotoIds: sorted.map(\.id),
                coverPhotoIds: coverIds,
                glowPhotoId: glowId,
                totalCount: sorted.count,
                videoCount: videoCount,
                screenshotCount: screenshotCount,
                chatCount: chatCount,
                realPhotoCount: realPhotoCount,
                unseenCount: unseenCount
            ))
        }
        candidates.sort { $0.dayKey > $1.dayKey }
        return candidates
    }

    static func unseenDaysCount(in candidates: [RandomDayCandidate]) -> Int {
        candidates.reduce(0) { $0 + ($1.unseenCount > 0 ? 1 : 0) }
    }

    /// 从正序列表挑出最多 3 格作为封皮展示：
    /// 优先挑非截图/聊天的实拍早/午/晚三张；不足 3 张实拍时从剩余照片里按序补齐。
    static func pickCoverFrameIndices(isNoise: [Bool]) -> [Int] {
        let n = isNoise.count
        guard n > 0 else { return [] }
        if n <= 3 { return Array(0..<n) }

        let realIndices = isNoise.indices.filter { !isNoise[$0] }
        if realIndices.count >= 3 {
            return [realIndices[0], realIndices[realIndices.count / 2], realIndices[realIndices.count - 1]]
        }
        if !realIndices.isEmpty {
            var picked = Set(realIndices)
            let noiseIndices = isNoise.indices.filter { isNoise[$0] }
            let need = 3 - picked.count
            if need == 1, let mid = noiseIndices[safe: noiseIndices.count / 2] {
                picked.insert(mid)
            } else if need >= 2, let first = noiseIndices.first, let last = noiseIndices.last {
                picked.insert(first)
                if picked.count < 3 { picked.insert(last) }
            }
            return picked.sorted()
        }
        return [0, n / 2, n - 1]
    }

    /// 四档加权抽签，跳过本次会话已抽过的日子（抽空后绕回，尽量不紧接着抽回上一天）。
    static func pickNext<R: RandomNumberGenerator>(
        from candidates: [RandomDayCandidate],
        excluding: Set<String>,
        lastDayKey: String?,
        today: Date,
        calendar: Calendar = .current,
        using rng: inout R
    ) -> RandomDayCandidate? {
        guard !candidates.isEmpty else { return nil }
        let unvisited = candidates.filter { !excluding.contains($0.dayKey) }
        let pool: [RandomDayCandidate]
        if !unvisited.isEmpty {
            pool = unvisited
        } else {
            let nonImmediate = candidates.filter { $0.dayKey != lastDayKey }
            pool = nonImmediate.isEmpty ? candidates : nonImmediate
        }

        let todayStart = calendar.startOfDay(for: today)
        func daysAgo(_ candidate: RandomDayCandidate) -> Int {
            let dayStart = calendar.startOfDay(for: candidate.date)
            return max(0, calendar.dateComponents([.day], from: dayStart, to: todayStart).day ?? 0)
        }

        let tier1 = pool.filter {
            $0.unseenCount > 0 && $0.realPhotoCount >= 1
                && (idealMinCount...idealMaxCount).contains($0.totalCount)
                && daysAgo($0) >= memoryMinDaysAgo
        }
        let tier2 = pool.filter {
            $0.unseenCount > 0 && $0.realPhotoCount >= 1 && $0.totalCount >= 2
        }
        let tier3 = pool.filter { $0.unseenCount > 0 }
        let tier4 = pool.filter { $0.realPhotoCount >= 1 && $0.totalCount >= 3 }

        let chosenPool = [tier1, tier2, tier3, tier4, pool].first { !$0.isEmpty } ?? pool
        guard chosenPool.count > 1 else { return chosenPool.first }

        var weights: [Double] = []
        weights.reserveCapacity(chosenPool.count)
        var totalWeight = 0.0
        for candidate in chosenPool {
            let age = daysAgo(candidate)
            var w = 1.0
            if age >= 365 { w *= 2.5 }
            else if age >= 180 { w *= 2.0 }
            else if age >= 60 { w *= 1.4 }
            if (8...30).contains(candidate.totalCount) { w *= 1.5 }
            weights.append(w)
            totalWeight += w
        }

        var cursor = Double.random(in: 0..<totalWeight, using: &rng)
        for (idx, w) in weights.enumerated() {
            cursor -= w
            if cursor <= 0 {
                return chosenPool[idx]
            }
        }
        return chosenPool.last
    }

    /// 距今相对时间描述（「3 年前」「4 个月前」「昨天」「今天」）。
    static func relativeAge(from date: Date, to today: Date, chinese: Bool, calendar: Calendar = .current) -> String {
        let start = calendar.startOfDay(for: date)
        let end = calendar.startOfDay(for: today)
        guard start <= end else { return chinese ? "今天" : "Today" }

        let comps = calendar.dateComponents([.year, .month, .day], from: start, to: end)
        let years = comps.year ?? 0
        let months = comps.month ?? 0
        let daysTotal = calendar.dateComponents([.day], from: start, to: end).day ?? 0

        if years >= 1 {
            return chinese ? "\(years) 年前" : (years == 1 ? "1 yr ago" : "\(years) yrs ago")
        }
        if months >= 1 {
            return chinese ? "\(months) 个月前" : "\(months) mo ago"
        }
        if daysTotal == 1 {
            return chinese ? "昨天" : "Yesterday"
        }
        if daysTotal > 1 {
            return chinese ? "\(daysTotal) 天前" : "\(daysTotal)d ago"
        }
        return chinese ? "今天" : "Today"
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// 封皮选片浏览栈：本轮内支持左滑前进、右滑回看之前抽过的日子，按栈顺序往返不丢失。
struct RandomDayBrowseStack<Item> {
    private(set) var items: [Item] = []
    private(set) var index: Int = -1

    var current: Item? { items.indices.contains(index) ? items[index] : nil }
    var canGoBack: Bool { index > 0 }
    var canGoForward: Bool { index >= 0 && index + 1 < items.count }

    mutating func reset(with item: Item) {
        items = [item]
        index = 0
    }

    mutating func push(_ item: Item) {
        if index >= 0 && index + 1 < items.count {
            items.removeLast(items.count - 1 - index)
        }
        items.append(item)
        index = items.count - 1
    }

    @discardableResult
    mutating func stepBack() -> Item? {
        guard canGoBack else { return nil }
        index -= 1
        return items[index]
    }

    @discardableResult
    mutating func stepForward() -> Item? {
        guard canGoForward else { return nil }
        index += 1
        return items[index]
    }

    mutating func updateFirst(where predicate: (Item) -> Bool, mutate: (inout Item) -> Void) {
        guard let idx = items.firstIndex(where: predicate) else { return }
        mutate(&items[idx])
    }
}

extension RandomDayBrowseStack: Equatable where Item: Equatable {}
extension RandomDayBrowseStack: Sendable where Item: Sendable {}
