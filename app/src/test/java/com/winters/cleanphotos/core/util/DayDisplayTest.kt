package com.winters.cleanphotos.core.util

import android.net.Uri
import com.winters.cleanphotos.domain.model.PhotoItem
import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale

class DayDisplayTest {
    private val shanghai = ZoneId.of("Asia/Shanghai")
    private val zh = Locale.SIMPLIFIED_CHINESE
    private val en = Locale.ENGLISH

    @Test
    fun cleanPageDate_isMonthDay() {
        val timestamp = LocalDate.of(2024, 9, 21)
            .atStartOfDay(shanghai)
            .toInstant()
            .toEpochMilli()

        assertEquals("9月21日", DayDisplay.cleanPageDate(timestamp, shanghai, zh))
        assertEquals("Sep 21", DayDisplay.cleanPageDate(timestamp, shanghai, en))
    }

    @Test
    fun monthTitle_splitsChineseNumeralAndUsesShortEnglishName() {
        val october = LocalDate.of(2026, 10, 21)
        val zhTitle = DayDisplay.monthTitle(october, zh)
        assertEquals("10", zhTitle.dayNumeral)
        assertEquals("月", zhTitle.monthLabel)
        val enTitle = DayDisplay.monthTitle(october, en)
        assertEquals("Oct", enTitle.dayNumeral)
        assertEquals("", enTitle.monthLabel)
    }

    @Test
    fun englishLocale_usesShortMonthAndWeekday() {
        val date = LocalDate.of(2026, 9, 2)
        assertEquals("Sep · Wed", DayDisplay.dayLabel(date, en).monthLabel)
        assertEquals("Sep 2 · Wed", DayDisplay.summaryEyebrow(date, en))
        assertEquals("9月2日 · 周三", DayDisplay.summaryEyebrow(date, zh))
        assertEquals("Sep", DayDisplay.monthName(9, en))
        assertEquals("9月", DayDisplay.monthName(9, zh))
    }

    @Test
    fun anyChineseRegion_usesChineseDateFormat() {
        assertEquals("9月2日", DayDisplay.cleanDate(LocalDate.of(2026, 9, 2), Locale.TRADITIONAL_CHINESE))
    }

    @Test
    fun cleanDateOfEpochDay_unknownIsNull() {
        assertEquals(null, DayDisplay.cleanDateOfEpochDay(Long.MIN_VALUE, en))
        assertEquals("Sep 2", DayDisplay.cleanDateOfEpochDay(LocalDate.of(2026, 9, 2).toEpochDay(), en))
    }

    @Test
    fun randomDayDateHelpers_formatYearCoverFilmEdgeAndMeta() {
        val date = LocalDate.of(2024, 9, 21)
        assertEquals("2024年9月21日", DayDisplay.cleanDateWithYear(date, zh))
        assertEquals("Sep 21, 2024", DayDisplay.cleanDateWithYear(date, en))
        assertNull(DayDisplay.cleanDateWithYearOfEpochDay(Long.MIN_VALUE, zh))
        assertEquals("2024年9月21日", DayDisplay.cleanDateWithYearOfEpochDay(date.toEpochDay(), zh))
        assertEquals("2024年 9月 21日", DayDisplay.coverFullDate(date, zh))
        assertEquals("Sep 21, 2024", DayDisplay.coverFullDate(date, en))
        assertEquals("9", DayDisplay.coverMonthSegment(date, zh))
        assertEquals("Sep", DayDisplay.coverMonthSegment(date, en))
        assertEquals("2024.09.21", DayDisplay.filmEdgeDate(date))

        val taken = date.atTime(9, 5).atZone(shanghai).toInstant().toEpochMilli()
        val photo = PhotoItem(
            id = 1L,
            uri = mockk<Uri>(relaxed = true),
            displayName = "IMG_1",
            dateTaken = taken,
            dateGroup = "September 21, 2024",
            size = 100L,
            width = 100,
            height = 100,
        )
        assertEquals("09:05", DayDisplay.photoTimeHHmm(photo, shanghai))
        assertEquals("2 年前 · 周六 · 09:05", DayDisplay.reviewMeta(photo, zh, shanghai, relativeAge = "2 年前"))
        assertEquals("2 yrs ago · Sat · 09:05", DayDisplay.reviewMeta(photo, en, shanghai, relativeAge = "2 yrs ago"))
        assertEquals("周六 · 09:05", DayDisplay.reviewMeta(photo, zh, shanghai))
    }
}
