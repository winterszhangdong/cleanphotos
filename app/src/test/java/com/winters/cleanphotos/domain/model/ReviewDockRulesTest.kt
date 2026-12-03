package com.winters.cleanphotos.domain.model

import com.winters.cleanphotos.TestPhotoData.createTestPhoto
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReviewDockRulesTest {
    @Test
    fun `底片袋会话最近优先_再同天_再常用_最多三只`() {
        fun album(name: String, count: Int) = PhotoAlbum("Pictures/$name/", name, count, emptyList())
        val used = album("used", 1)
        val sameDay = album("same day", 1)
        val logged = album("logged", 1)
        val large = album("large", 1000)
        val day = "December 03, 2026"
        val log = listOf(
            FilingRecord(1, sameDay.relativePath, day, 10),
            FilingRecord(2, logged.relativePath, "December 02, 2026", 12),
        )
        val targets = ReviewDockRules.targets(listOf(large, sameDay, used, logged), listOf(used), day, log, ReviewScope.Favorites)
        assertEquals(listOf(
            ReviewDropTarget.Unfavorite, ReviewDropTarget.Album(used),
            ReviewDropTarget.Album(sameDay), ReviewDropTarget.Album(logged), ReviewDropTarget.More,
        ), targets)
        assertEquals(listOf(ReviewDropTarget.Favorite, ReviewDropTarget.More),
            ReviewDockRules.targets(emptyList(), emptyList(), null, emptyList(), ReviewScope.AllPhotos))
        assertEquals(ReviewDropTarget.Album(sameDay), ReviewDockRules.targets(
            listOf(large, sameDay), emptyList(), day, emptyList(), ReviewScope.AllPhotos,
            setOf(sameDay.relativePath),
        )[1])
    }

    @Test
    fun `系统归集目录及无目录算未归档_已暂存排除`() {
        val photo = createTestPhoto(1)
        for (path in listOf(null, "DCIM/Camera/", "Pictures/Screenshots/", "DCIM/截图/", "Download/site/",
            "Pictures/WeiXin/", "Pictures/QQ/", "Android/media/com.whatsapp/WhatsApp/Media/", "Telegram/Telegram Images/")) {
            assertTrue(path, UnfiledFilterRules.matches(photo.copy(relativePath = path), emptySet()))
            assertFalse(path, UnfiledFilterRules.matches(photo.copy(relativePath = path), setOf(1L)))
        }
        assertFalse(UnfiledFilterRules.matches(photo.copy(relativePath = "Pictures/旅行/"), emptySet()))
        assertFalse(UnfiledFilterRules.matches(photo.copy(relativePath = "Pictures/Download backups/"), emptySet()))
    }
}
