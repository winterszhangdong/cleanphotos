package com.winters.cleanphotos.feature.allphotos

import com.winters.cleanphotos.TestPhotoData
import com.winters.cleanphotos.domain.model.PhotoDaySection
import com.winters.cleanphotos.domain.model.SectionHeader
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DayExpandTest {
    @Test
    fun grid_shows_only_the_expanded_days_overflow() {
        val sections = listOf(day("a", 1..8, 9..10, year = 2024), day("b", 11..12, 13..14))
        assertEquals((1L..8).toList() + (11L..12).toList(), DayExpand.gridPhotos(sections, null).map { it.id })
        assertEquals((1L..10).toList() + (11L..12).toList(), DayExpand.gridPhotos(sections, "a").map { it.id })
        assertEquals((1L..8).toList() + (11L..14).toList(), DayExpand.gridPhotos(sections, "b").map { it.id })
    }

    @Test
    fun keys_match_the_grid_items() {
        val sections = listOf(day("a", 1..2, 3..3, year = 2024), day("b", 4..4))
        assertEquals(
            listOf("year-2024-a", "a", 1L, 2L, "more-a", "b", 4L),
            DayExpand.gridKeys(sections, null),
        )
        assertEquals(
            listOf("year-2024-a", "a", 1L, 2L, 3L, "b", 4L),
            DayExpand.gridKeys(sections, "a"),
        )
        val month = day("2026-10", 1..12, header = SectionHeader.Month)
        assertEquals(listOf("2026-10") + (1L..12).toList(), DayExpand.gridKeys(listOf(month), "2026-10"))
    }

    @Test
    fun opening_a_visible_more_row_does_not_scroll() {
        val sections = listOf(day("a", 1..8, 9..10, year = 2024), day("b", 11..12))
        // 「还有 N 张」自己在视口顶上：前缀没变，展开后第一张被挡住的照片落在同一下标。
        val more = DayExpand.gridKeys(sections, null).indexOf("more-a")
        assertNull(DayExpand.scrollAfterToggle(sections, null, "a", more, 12))
        assertNull(DayExpand.scrollAfterToggle(sections, null, "a", 2, 0))
    }

    @Test
    fun opening_pushes_the_anchor_when_items_above_it_change() {
        val sections = listOf(day("a", 1..8, 9..10, year = 2024), day("b", 11..12))
        val headerB = DayExpand.gridKeys(sections, null).indexOf("b")
        assertEquals(
            DayExpand.gridKeys(sections, "a").indexOf("b") to 4,
            DayExpand.scrollAfterToggle(sections, null, "a", headerB, 4),
        )
    }

    @Test
    fun collapse_returns_to_the_date_row_only_after_it_has_left() {
        val sections = listOf(day("a", 1..8, 9..10, year = 2024), day("b", 11..12))
        val header = DayExpand.gridKeys(sections, null).indexOf("a")
        assertNull(DayExpand.scrollAfterToggle(sections, "a", null, header, 8))
        assertEquals(header to 0, DayExpand.scrollAfterToggle(sections, "a", null, header + 3, 8))
        assertNull(DayExpand.scrollAfterToggle(sections, "a", "a", header + 3, 0))
        assertNull(DayExpand.scrollAfterToggle(sections, "a", null, -1, 0))
    }

    @Test
    fun switching_days_while_overflow_is_at_the_top_lands_on_the_next_row() {
        val sections = listOf(day("a", 1..8, 9..10, year = 2024), day("b", 11..18, 19..20))
        val expanded = DayExpand.gridKeys(sections, "a")
        val overflow = expanded.indexOf(9L)
        val next = DayExpand.scrollAfterToggle(sections, "a", "b", overflow + 1, 6)
        assertEquals(DayExpand.gridKeys(sections, "b").indexOf("b") to 0, next)
    }

    @Test
    fun leaving_immersive_lands_on_the_date_grouped_photo() {
        val sections = listOf(day("a", 1..4, year = 2024), day("b", 5..8, year = 2023))
        val immersive = 4
        val grouped = DayExpand.gridKeys(sections, null).indexOf(5L)
        assertTrue(grouped != immersive)
        assertEquals(grouped, DayExpand.indexAfterLeave(sections, immersive = true, expandedDayKey = null, firstIndex = immersive))
        assertEquals(5L, DayExpand.photoIdOnImmersiveGrid(sections, immersive))
        assertNull(DayExpand.indexAfterLeave(sections, immersive = true, expandedDayKey = null, firstIndex = 99))
    }

    @Test
    fun leaving_an_expanded_overflow_photo_lands_on_the_day_header() {
        val sections = listOf(day("a", 1..8, 9..12, year = 2024), day("b", 13..14))
        val collapsed = DayExpand.gridKeys(sections, null)
        val header = collapsed.indexOf("a")
        assertTrue(header > 0)
        val overflow = DayExpand.gridKeys(sections, "a").indexOf(9L)
        assertEquals(header, DayExpand.indexAfterLeave(sections, immersive = false, expandedDayKey = "a", firstIndex = overflow))
        assertEquals(header, DayExpand.indexInCollapsedGrid(sections, 9L))
        assertNull(DayExpand.indexInCollapsedGrid(sections, 99L))
    }

    @Test
    fun leaving_date_grouped_without_an_expanded_day_does_not_move() {
        val sections = listOf(day("a", 1..4, year = 2024), day("b", 5..8, year = 2023))
        assertNull(DayExpand.indexAfterLeave(sections, immersive = false, expandedDayKey = null, firstIndex = 4))
        assertNull(DayExpand.indexAfterLeave(sections, immersive = false, expandedDayKey = null, firstIndex = 0))
        val header = DayExpand.gridKeys(sections, null).indexOf("a")
        assertNull(DayExpand.indexAfterLeave(sections, immersive = false, expandedDayKey = "a", firstIndex = header))
    }

    @Test
    fun pin_follows_the_collapsing_chrome_and_stops_at_the_status_bar() {
        assertEquals(100f, dayHeaderPinY(40f, 60f, 0f))
        assertEquals(70f, dayHeaderPinY(40f, 60f, -30f))
        assertEquals(40f, dayHeaderPinY(40f, 60f, -60f))
        assertEquals(40f, dayHeaderPinY(40f, 60f, -80f))
    }

    @Test
    fun day_key_of_a_grid_item_keeps_dashes_in_the_day() {
        val days = setOf("2024-05-20")
        assertEquals("2024-05-20", dayKeyOfGridItem("2024-05-20", days))
        assertEquals("2024-05-20", dayKeyOfGridItem("more-2024-05-20", days))
        assertEquals("2024-05-20", dayKeyOfGridItem("year-2024-2024-05-20", days))
        assertNull(dayKeyOfGridItem("year-2024", days))
        assertNull(dayKeyOfGridItem(1L, days))
        assertNull(dayKeyOfGridItem("other", days))
    }

    @Test
    fun sticky_candidates_fill_the_gap_between_visible_days() {
        val ordered = listOf("a", "b", "c")
        val photoToDay = mapOf(1L to "a", 2L to "c")
        assertEquals(
            listOf("a", "b", "c"),
            stickyCandidateDayKeys(listOf("year-2024-a", 1L, 2L), ordered, photoToDay),
        )
        assertEquals(emptyList<String>(), stickyCandidateDayKeys(emptyList(), ordered, photoToDay))
        assertEquals(listOf("c"), stickyCandidateDayKeys(listOf(2L), ordered, photoToDay))
    }

    @Test
    fun sticky_header_hides_until_the_real_row_passes_the_pin() {
        assertNull(dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = null, lastItemTop = null, lastItemHeight = null, sectionVisible = false))
        assertNull(dayHeaderStickY(200, 50, headerTop = 200, nextHeaderTop = null, lastItemTop = null, lastItemHeight = null, sectionVisible = true))
        assertNull(dayHeaderStickY(200, 50, headerTop = 240, nextHeaderTop = null, lastItemTop = 400, lastItemHeight = 100, sectionVisible = true))
        assertEquals(200, dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = null, lastItemTop = null, lastItemHeight = null, sectionVisible = true))
        assertEquals(200, dayHeaderStickY(200, 50, headerTop = 40, nextHeaderTop = null, lastItemTop = null, lastItemHeight = null, sectionVisible = true))
        // 列表最后一天：没有下一天，日期行跟着最后一张的底边上推。
        assertEquals(150, dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = null, lastItemTop = 80, lastItemHeight = 120, sectionVisible = true))
        // 最后一张还露着一截：日期行跟着上移，但还没整行离开。
        assertEquals(-10, dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = null, lastItemTop = -40, lastItemHeight = 80, sectionVisible = true))
        // 最后一张的底边已经到视口外：叠层整行离开。
        assertNull(dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = null, lastItemTop = -80, lastItemHeight = 50, sectionVisible = true))
    }

    @Test
    fun sticky_header_stays_on_the_pin_until_the_next_day_arrives() {
        // 下一天还在针线下面：贴住。最后一张即使已经到了，中间隔着年份行也不提前推。
        assertEquals(
            200,
            dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = 280, lastItemTop = 80, lastItemHeight = 120, sectionVisible = true),
        )
        // 下一天已经碰到这一行：仍然停在针上，不往上滑走。
        assertEquals(
            200,
            dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = 220, lastItemTop = 80, lastItemHeight = 120, sectionVisible = true),
        )
        // 下一天的顶边到了针，或已经过了针：这一行让位，不滑到针线上方。
        assertNull(
            dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = 200, lastItemTop = 80, lastItemHeight = 120, sectionVisible = true),
        )
        assertNull(
            dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = -10, lastItemTop = -80, lastItemHeight = 50, sectionVisible = true),
        )
        // 下一天还在视口下面：停在针上，不按最后一张提前推。
        assertEquals(
            200,
            dayHeaderStickY(200, 50, headerTop = null, nextHeaderTop = Int.MAX_VALUE, lastItemTop = 80, lastItemHeight = 120, sectionVisible = true),
        )
    }

    @Test
    fun in_flow_date_hides_once_it_passes_the_pin() {
        assertFalse(inFlowDateHidden(200, 200))
        assertFalse(inFlowDateHidden(240, 200))
        assertTrue(inFlowDateHidden(199, 200))
    }

    @Test
    fun leaving_with_headerOffset_shifts_returned_grid_index() {
        val sections = listOf(day("a", 1..4, year = 2024), day("b", 5..8, year = 2023))
        val immersive = 4
        val grouped = DayExpand.gridKeys(sections, null).indexOf(5L)
        assertEquals(
            grouped + 1,
            DayExpand.indexAfterLeave(sections, immersive = true, expandedDayKey = null, firstIndex = immersive, headerOffset = 1),
        )
        assertEquals(grouped + 1, DayExpand.indexInCollapsedGrid(sections, 5L, headerOffset = 1))
        assertNull(DayExpand.indexInCollapsedGrid(sections, 999L, headerOffset = 1))
    }

    private fun day(
        key: String,
        photos: IntRange,
        overflow: IntRange = IntRange.EMPTY,
        year: Int? = null,
        header: SectionHeader = SectionHeader.Day,
    ): PhotoDaySection {
        fun items(ids: IntRange) = ids.map { TestPhotoData.createTestPhoto(it.toLong(), dateGroup = key) }
        val shown = items(photos)
        val rest = items(overflow)
        return PhotoDaySection(
            dayKey = key,
            date = null,
            yearHeader = year,
            photos = shown,
            totalCount = shown.size + rest.size,
            unseenCount = shown.size + rest.size,
            header = header,
            selectableIds = (shown + rest).map { it.id },
            overflow = rest,
        )
    }
}
