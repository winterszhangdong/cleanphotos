package com.winters.cleanphotos.domain.rules

import android.net.Uri
import com.winters.cleanphotos.domain.model.DayKey
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PlaceName
import com.winters.cleanphotos.domain.model.RandomDayPhotoInput
import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId
import kotlin.random.Random

class RandomDayRulesTest {
    private val zone = ZoneId.of("Asia/Shanghai")
    private val today = LocalDate.of(2026, 11, 26)

    @Test
    fun buildCandidatesFiltersFavoriteTrashedUnknownAndSortsIntraDayChronologically() {
        val d1 = LocalDate.of(2024, 5, 1)
        val d2 = LocalDate.of(2024, 5, 10)
        fun p(
            id: Long,
            date: LocalDate,
            hour: Int,
            fav: Boolean = false,
            trashed: Boolean = false,
            unknown: Boolean = false,
            type: MediaType = MediaType.Image,
            path: String = "DCIM/Camera/",
        ) = PhotoItem(
            id = id,
            uri = mockk<Uri>(relaxed = true),
            displayName = "IMG_$id",
            dateTaken = date.atTime(hour, 0).atZone(zone).toInstant().toEpochMilli(),
            dateGroup = if (unknown) DayKey.UNKNOWN else DayKey.of(date),
            size = 1000L,
            width = 100,
            height = 100,
            mediaType = type,
            relativePath = path,
            isFavorite = fav,
            isTrashed = trashed,
        )

        val photos = listOf(
            p(10L, d1, 18),
            p(5L, d1, 9, path = "Pictures/Screenshots/"),
            p(3L, d1, 9), // 同时间戳 id 更小排前面
            p(12L, d1, 12, fav = true),
            p(13L, d1, 12, trashed = true),
            p(14L, d1, 12, unknown = true),
            p(20L, d2, 15, type = MediaType.Video),
            p(21L, d2, 16, path = "Pictures/WeiXin/"),
        )
        val candidates = RandomDayRules.buildCandidates(photos, seenIds = setOf(3L, 20L), zone = zone)
        assertEquals(listOf(DayKey.of(d2), DayKey.of(d1)), candidates.map { it.dayKey })

        val cand1 = candidates[1]
        assertEquals(listOf(3L, 5L, 10L), cand1.orderedPhotoIds)
        assertEquals(3, cand1.totalCount)
        assertEquals(1, cand1.screenshotCount)
        assertEquals(2, cand1.realPhotoCount)
        assertEquals(2, cand1.unseenCount)

        val cand2 = candidates[0]
        assertEquals(listOf(20L, 21L), cand2.orderedPhotoIds)
        assertEquals(1, cand2.videoCount)
        assertEquals(1, cand2.chatCount)
        assertEquals(1, cand2.realPhotoCount)
        assertEquals(1, cand2.unseenCount)
    }

    @Test
    fun pickCoverFrameIndicesPrioritizesRealPhotosAndFillsFromNoiseWhenShort() {
        assertEquals(emptyList<Int>(), RandomDayRules.pickCoverFrameIndices(emptyList()))
        assertEquals(listOf(0, 1), RandomDayRules.pickCoverFrameIndices(listOf(true, false)))

        // 实拍 >= 3：跳过噪声取首、中、尾实拍
        val isNoise = listOf(true, false, true, false, false, false, true, false)
        assertEquals(listOf(1, 4, 7), RandomDayRules.pickCoverFrameIndices(isNoise))

        // 仅 1 张实拍：保留实拍并从噪声首尾补齐 3 格
        assertEquals(listOf(0, 2, 3), RandomDayRules.pickCoverFrameIndices(listOf(true, true, false, true)))

        // 全是噪声：按首/中/尾抽取
        assertEquals(listOf(0, 2, 4), RandomDayRules.pickCoverFrameIndices(listOf(true, true, true, true, true)))
    }

    @Test
    fun pickNextFollowsTierPriorityAndWrapAround() {
        val tier1 = candidate(today.minusDays(30), count = 8, real = 8, unseen = 2, tag = "t1")
        val tier2 = candidate(today.minusDays(2), count = 3, real = 3, unseen = 1, tag = "t2")
        val tier3 = candidate(today.minusDays(20), count = 3, real = 0, unseen = 3, tag = "t3")
        val tier4 = candidate(today.minusDays(40), count = 4, real = 4, unseen = 0, tag = "t4")

        val random = Random(1234L)
        assertEquals(tier1.dayKey, RandomDayRules.pickNext(listOf(tier4, tier3, tier2, tier1), emptySet(), null, today, random)?.dayKey)
        assertEquals(tier2.dayKey, RandomDayRules.pickNext(listOf(tier4, tier3, tier2), emptySet(), null, today, random)?.dayKey)
        assertEquals(tier3.dayKey, RandomDayRules.pickNext(listOf(tier4, tier3), emptySet(), null, today, random)?.dayKey)
        assertEquals(tier4.dayKey, RandomDayRules.pickNext(listOf(tier4), emptySet(), null, today, random)?.dayKey)

        // 全集都已在 excluding 时，尽量避开 lastDayKey
        val a = candidate(today.minusDays(30), count = 6, real = 6, unseen = 2, tag = "a")
        val b = candidate(today.minusDays(31), count = 6, real = 6, unseen = 2, tag = "b")
        assertEquals(
            b.dayKey,
            RandomDayRules.pickNext(listOf(a, b), excluding = setOf(a.dayKey, b.dayKey), lastDayKey = a.dayKey, today = today, random = random)?.dayKey,
        )
        // 仅一天时允许返回自身
        assertEquals(
            a.dayKey,
            RandomDayRules.pickNext(listOf(a), excluding = setOf(a.dayKey), lastDayKey = a.dayKey, today = today, random = random)?.dayKey,
        )
    }

    @Test
    fun browseStackSupportsResetPushBackForwardTruncateAndInPlaceUpdate() {
        val stack = RandomDayBrowseStack<Pair<String, String?>>()
        assertNull(stack.current)
        assertFalse(stack.canGoBack)
        assertFalse(stack.canGoForward)

        stack.reset("A" to null)
        stack.push("B" to null)
        stack.push("C" to null)
        assertEquals("C" to null, stack.current)
        assertTrue(stack.canGoBack)
        assertFalse(stack.canGoForward)

        assertEquals("B" to null, stack.stepBack())
        assertTrue(stack.canGoForward)
        stack.updateFirst({ it.first == "A" }) { "A" to "Beijing" }
        assertEquals("A" to "Beijing", stack.stepBack())
        assertEquals("B" to null, stack.stepForward())

        // 回退状态下 push 新项应截断旧前进分支 C
        stack.push("D" to null)
        assertFalse(stack.canGoForward)
        assertEquals(listOf("A" to "Beijing", "B" to null, "D" to null), stack.items)
    }

    @Test
    fun inviteThresholdAndRelativeAgeMatchSpec() {
        assertTrue(RandomDayRules.shouldShowInvite(hasSeenInvite = false, candidateCount = 2, totalPhotoCount = 6))
        assertFalse(RandomDayRules.shouldShowInvite(hasSeenInvite = true, candidateCount = 2, totalPhotoCount = 6))
        assertFalse(RandomDayRules.shouldShowInvite(hasSeenInvite = false, candidateCount = 1, totalPhotoCount = 10))
        assertFalse(RandomDayRules.shouldShowInvite(hasSeenInvite = false, candidateCount = 2, totalPhotoCount = 5))

        assertEquals("今天", RandomDayRules.relativeAge(today, today, chinese = true))
        assertEquals("Today", RandomDayRules.relativeAge(today, today, chinese = false))
        assertEquals("昨天", RandomDayRules.relativeAge(today.minusDays(1), today, chinese = true))
        assertEquals("Yesterday", RandomDayRules.relativeAge(today.minusDays(1), today, chinese = false))
        assertEquals("5 天前", RandomDayRules.relativeAge(today.minusDays(5), today, chinese = true))
        assertEquals("5d ago", RandomDayRules.relativeAge(today.minusDays(5), today, chinese = false))
        assertEquals("3 个月前", RandomDayRules.relativeAge(today.minusMonths(3), today, chinese = true))
        assertEquals("3 mo ago", RandomDayRules.relativeAge(today.minusMonths(3), today, chinese = false))
        assertEquals("1 年前", RandomDayRules.relativeAge(today.minusYears(1), today, chinese = true))
        assertEquals("1 yr ago", RandomDayRules.relativeAge(today.minusYears(1), today, chinese = false))
        assertEquals("3 年前", RandomDayRules.relativeAge(today.minusYears(3), today, chinese = true))
        assertEquals("3 yrs ago", RandomDayRules.relativeAge(today.minusYears(3), today, chinese = false))
    }

    private fun candidate(date: LocalDate, count: Int, real: Int, unseen: Int, tag: String) =
        RandomDayRules.buildCandidates(
            (0 until count).map { idx ->
                RandomDayPhotoInput(
                    id = (tag.hashCode().toLong() and 0xFFFFL) * 100L + idx,
                    dayKey = DayKey.of(date),
                    dateTakenMs = 1_000L + idx,
                    date = date,
                    isUnseen = idx < unseen,
                    isVideo = false,
                    isScreenshot = idx >= real,
                    isChat = false,
                )
            },
        ).single().also { assertNotNull(it) }
}
