package com.winters.cleanphotos.domain.rules

import com.winters.cleanphotos.domain.model.DayKey
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.RandomDayCandidate
import com.winters.cleanphotos.domain.model.RandomDayPhotoInput
import com.winters.cleanphotos.domain.model.SmartFilterRules
import java.time.Instant
import java.time.LocalDate
import java.time.Period
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.time.temporal.ChronoUnit
import kotlin.random.Random

/** 随机一天抽签与封皮纯逻辑（无 UI / MediaStore 依赖，逐条对齐 iOS `RandomDayRules.swift`）。 */
object RandomDayRules {
    const val IDEAL_MIN_COUNT = 5
    const val IDEAL_MAX_COUNT = 40
    const val MEMORY_MIN_DAYS_AGO = 14
    const val INVITE_MIN_DAYS = 2
    const val INVITE_MIN_PHOTOS = 6

    fun shouldShowInvite(hasSeenInvite: Boolean, candidateCount: Int, totalPhotoCount: Int): Boolean =
        !hasSeenInvite && candidateCount >= INVITE_MIN_DAYS && totalPhotoCount >= INVITE_MIN_PHOTOS

    /** 将可见相册照片转换为候选日列表（排除已收藏、已移入垃圾桶及无日期项）。 */
    fun buildCandidates(
        photos: List<PhotoItem>,
        seenIds: Set<Long>,
        zone: ZoneId = ZoneId.systemDefault(),
    ): List<RandomDayCandidate> {
        val inputs = ArrayList<RandomDayPhotoInput>(photos.size)
        for (photo in photos) {
            if (photo.isFavorite || photo.isTrashed || photo.dateGroup == DayKey.UNKNOWN) continue
            val date = photoDateOf(photo, zone) ?: continue
            val dateTakenMs = photo.dateTaken?.takeIf { it > 0L }
                ?: date.atStartOfDay(zone).toInstant().toEpochMilli()
            inputs.add(
                RandomDayPhotoInput(
                    id = photo.id,
                    dayKey = photo.dateGroup,
                    dateTakenMs = dateTakenMs,
                    date = date,
                    isUnseen = photo.id !in seenIds,
                    isVideo = photo.mediaType == MediaType.Video,
                    isScreenshot = SmartFilterRules.isScreenshot(photo),
                    isChat = SmartFilterRules.isChatApp(photo),
                ),
            )
        }
        return buildCandidates(inputs)
    }

    /** 将平铺输入按日分组，过滤掉未知日期，组内按 `(dateTakenMs ASC, id ASC)` 正序排列。 */
    fun buildCandidates(items: List<RandomDayPhotoInput>): List<RandomDayCandidate> {
        val grouped = LinkedHashMap<String, MutableList<RandomDayPhotoInput>>()
        for (item in items) {
            if (item.dayKey == DayKey.UNKNOWN) continue
            grouped.getOrPut(item.dayKey) { ArrayList() }.add(item)
        }
        val candidates = ArrayList<RandomDayCandidate>(grouped.size)
        val intraDayComparator = compareBy<RandomDayPhotoInput> { it.dateTakenMs }.thenBy { it.id }

        for ((dayKey, rawDayItems) in grouped) {
            val sorted = rawDayItems.sortedWith(intraDayComparator)
            val first = sorted.firstOrNull() ?: continue
            var videoCount = 0
            var screenshotCount = 0
            var chatCount = 0
            var realPhotoCount = 0
            var unseenCount = 0
            val isNoise = ArrayList<Boolean>(sorted.size)

            for (item in sorted) {
                if (item.isVideo) videoCount++
                if (item.isScreenshot) screenshotCount++
                if (item.isChat) chatCount++
                if (item.isUnseen) unseenCount++
                val noise = item.isScreenshot || item.isChat
                isNoise.add(noise)
                if (!noise) realPhotoCount++
            }

            val coverIndices = pickCoverFrameIndices(isNoise)
            val coverIds = coverIndices.map { sorted[it].id }
            val glowId = if (coverIds.size >= 2) coverIds[1] else coverIds.firstOrNull()

            candidates.add(
                RandomDayCandidate(
                    dayKey = dayKey,
                    date = first.date,
                    orderedPhotoIds = sorted.map { it.id },
                    coverPhotoIds = coverIds,
                    glowPhotoId = glowId,
                    totalCount = sorted.size,
                    videoCount = videoCount,
                    screenshotCount = screenshotCount,
                    chatCount = chatCount,
                    realPhotoCount = realPhotoCount,
                    unseenCount = unseenCount,
                ),
            )
        }
        // Android 的 DayKey.of 使用英文月份名（"MMMM dd, yyyy"），不能按字符串字典序排，必须按真实日期倒序
        candidates.sortWith(compareByDescending<RandomDayCandidate> { it.date }.thenByDescending { it.dayKey })
        return candidates
    }

    fun unseenDaysCount(candidates: List<RandomDayCandidate>): Int =
        candidates.count { it.unseenCount > 0 }

    /**
     * 从正序列表挑出最多 3 格作为封皮展示：
     * 优先挑非截图/聊天的实拍早/午/晚三张；不足 3 张实拍时从剩余照片里按序补齐。
     */
    fun pickCoverFrameIndices(isNoise: List<Boolean>): List<Int> {
        val n = isNoise.size
        if (n <= 0) return emptyList()
        if (n <= 3) return (0 until n).toList()

        val realIndices = isNoise.indices.filter { !isNoise[it] }
        if (realIndices.size >= 3) {
            return listOf(realIndices.first(), realIndices[realIndices.size / 2], realIndices.last())
        }
        if (realIndices.isNotEmpty()) {
            val picked = LinkedHashSet<Int>(realIndices)
            val noiseIndices = isNoise.indices.filter { isNoise[it] }
            val need = 3 - picked.size
            if (need == 1) {
                noiseIndices.getOrNull(noiseIndices.size / 2)?.let { picked.add(it) }
            } else if (need >= 2) {
                noiseIndices.firstOrNull()?.let { picked.add(it) }
                if (picked.size < 3) {
                    noiseIndices.lastOrNull()?.let { picked.add(it) }
                }
            }
            return picked.sorted()
        }
        return listOf(0, n / 2, n - 1)
    }

    /** 四档加权抽签，跳过本次会话已抽过的日子（抽空后绕回，尽量不紧接着抽回上一天）。 */
    fun pickNext(
        candidates: List<RandomDayCandidate>,
        excluding: Set<String>,
        lastDayKey: String?,
        today: LocalDate,
        random: Random = Random.Default,
    ): RandomDayCandidate? {
        if (candidates.isEmpty()) return null
        val unvisited = candidates.filter { it.dayKey !in excluding }
        val pool = if (unvisited.isNotEmpty()) {
            unvisited
        } else {
            val nonImmediate = candidates.filter { it.dayKey != lastDayKey }
            if (nonImmediate.isEmpty()) candidates else nonImmediate
        }

        fun daysAgo(candidate: RandomDayCandidate): Int =
            ChronoUnit.DAYS.between(candidate.date, today).coerceAtLeast(0).toInt()

        val tier1 = pool.filter {
            it.unseenCount > 0 && it.realPhotoCount >= 1 &&
                it.totalCount in IDEAL_MIN_COUNT..IDEAL_MAX_COUNT &&
                daysAgo(it) >= MEMORY_MIN_DAYS_AGO
        }
        val tier2 = pool.filter {
            it.unseenCount > 0 && it.realPhotoCount >= 1 && it.totalCount >= 2
        }
        val tier3 = pool.filter { it.unseenCount > 0 }
        val tier4 = pool.filter { it.realPhotoCount >= 1 && it.totalCount >= 3 }

        val chosenPool = listOf(tier1, tier2, tier3, tier4, pool).firstOrNull { it.isNotEmpty() } ?: pool
        if (chosenPool.size <= 1) return chosenPool.firstOrNull()

        val weights = DoubleArray(chosenPool.size)
        var totalWeight = 0.0
        for (i in chosenPool.indices) {
            val candidate = chosenPool[i]
            val age = daysAgo(candidate)
            var w = 1.0
            when {
                age >= 365 -> w *= 2.5
                age >= 180 -> w *= 2.0
                age >= 60 -> w *= 1.4
            }
            if (candidate.totalCount in 8..30) w *= 1.5
            weights[i] = w
            totalWeight += w
        }

        var cursor = random.nextDouble(totalWeight)
        for (i in chosenPool.indices) {
            cursor -= weights[i]
            if (cursor <= 0.0) return chosenPool[i]
        }
        return chosenPool.last()
    }

    /** 距今相对时间描述（「3 年前」「4 个月前」「昨天」「今天」）。 */
    fun relativeAge(date: LocalDate, today: LocalDate, chinese: Boolean): String {
        if (date > today) return if (chinese) "今天" else "Today"
        val period = Period.between(date, today)
        val years = period.years
        val months = period.months
        val daysTotal = ChronoUnit.DAYS.between(date, today).toInt()

        if (years >= 1) {
            return if (chinese) "$years 年前" else if (years == 1) "1 yr ago" else "$years yrs ago"
        }
        if (months >= 1) {
            return if (chinese) "$months 个月前" else "$months mo ago"
        }
        if (daysTotal == 1) {
            return if (chinese) "昨天" else "Yesterday"
        }
        if (daysTotal > 1) {
            return if (chinese) "$daysTotal 天前" else "${daysTotal}d ago"
        }
        return if (chinese) "今天" else "Today"
    }

    private fun photoDateOf(photo: PhotoItem, zone: ZoneId): LocalDate? {
        val taken = photo.dateTaken
        if (taken != null && taken > 0L) {
            return Instant.ofEpochMilli(taken).atZone(zone).toLocalDate()
        }
        if (photo.dateGroup == DayKey.UNKNOWN) return null
        return try {
            DayKey.parse(photo.dateGroup)
        } catch (_: DateTimeParseException) {
            try {
                LocalDate.parse(photo.dateGroup, DateTimeFormatter.ISO_LOCAL_DATE)
            } catch (_: DateTimeParseException) {
                null
            }
        }
    }
}

/** 封皮选片浏览栈：本轮内支持左滑前进、右滑回看之前抽过的日子，按栈顺序往返不丢失。 */
class RandomDayBrowseStack<Item> {
    private val _items = ArrayList<Item>()
    val items: List<Item> get() = _items

    var index: Int = -1
        private set

    val current: Item? get() = _items.getOrNull(index)
    val canGoBack: Boolean get() = index > 0
    val canGoForward: Boolean get() = index >= 0 && index + 1 < _items.size

    fun reset(item: Item) {
        _items.clear()
        _items.add(item)
        index = 0
    }

    fun push(item: Item) {
        if (index >= 0 && index + 1 < _items.size) {
            _items.subList(index + 1, _items.size).clear()
        }
        _items.add(item)
        index = _items.size - 1
    }

    fun stepBack(): Item? {
        if (!canGoBack) return null
        index -= 1
        return _items[index]
    }

    fun stepForward(): Item? {
        if (!canGoForward) return null
        index += 1
        return _items[index]
    }

    fun updateFirst(predicate: (Item) -> Boolean, transform: (Item) -> Item) {
        for (i in _items.indices) {
            val item = _items[i]
            if (predicate(item)) {
                _items[i] = transform(item)
                return
            }
        }
    }
}
