package com.winters.cleanphotos.core.navigation

import org.junit.Assert.assertEquals
import org.junit.Test

class NavRoutesTest {
    @Test
    fun `清理路由携带两个独立筛选值`() {
        assertEquals(
            "review/7/NewestFirst/AllPhotos/AllPhotos?unseenOnly=false&unfiledOnly=true",
            NavRoutes.reviewRoute(7, "NewestFirst", "AllPhotos", "AllPhotos", unfiledOnly = true),
        )
        assertEquals(
            "review/7/NewestFirst/AllPhotos/Favorites?unseenOnly=false&unfiledOnly=false",
            NavRoutes.reviewRoute(7, "NewestFirst", "AllPhotos", "Favorites"),
        )
    }

    @Test
    fun `整理全部使用跨天印样表路由`() {
        assertEquals("contact_sheet/__all__", NavRoutes.contactSheetRoute(NavRoutes.CONTACT_SHEET_ALL_DAYS))
    }
}
