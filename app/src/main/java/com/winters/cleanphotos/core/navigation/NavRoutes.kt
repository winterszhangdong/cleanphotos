package com.winters.cleanphotos.core.navigation

import android.net.Uri
import com.winters.cleanphotos.domain.model.PlaceName

/**
 * 应用导航路由定义。
 *
 * REVIEW 路由包含 photoId、sortOrder、filterMode、scope，以及可选的 unseenOnly、unfiledOnly。
 * 确保清理页的切换顺序与入口页一致，且手势语义由 scope 决定。
 * unseenOnly 默认 false，收藏页不传时不叠加「只看没看过」。
 */
object NavRoutes {
    const val ALL_PHOTOS = "all_photos"
    const val FAVORITES = "favorites"
    const val REVIEW = "review/{photoId}/{sortOrder}/{filterMode}/{scope}?unseenOnly={unseenOnly}&unfiledOnly={unfiledOnly}"
    const val RANDOM_DAY = "random_day?dayKey={dayKey}&placeZh={placeZh}&placeEn={placeEn}"
    const val TRASH = "trash"
    /** groupKey 含逗号，导航前要编码。 */
    const val SIMILAR_COMPARE = "similar/{groupKey}/{photoId}"
    /** 印样表：收藏里某一天。dayKey 含空格和逗号，导航前要编码。 */
    const val CONTACT_SHEET_ALL_DAYS = "__all__"
    const val CONTACT_SHEET = "contact_sheet/{dayKey}"

    /**
     * 构造清理页路由，携带排序、过滤、scope，以及「只看没看过」。
     */
    fun reviewRoute(
        photoId: Long,
        sortOrder: String,
        filterMode: String,
        scope: String,
        unseenOnly: Boolean = false,
        unfiledOnly: Boolean = false,
    ): String {
        return "review/$photoId/$sortOrder/$filterMode/$scope?unseenOnly=$unseenOnly&unfiledOnly=$unfiledOnly"
    }

    fun randomDayRoute(seedDayKey: String? = null, seedPlace: PlaceName? = null): String {
        if (seedDayKey == null) return "random_day"
        val base = "random_day?dayKey=${Uri.encode(seedDayKey)}"
        return if (seedPlace != null) {
            "$base&placeZh=${Uri.encode(seedPlace.zh)}&placeEn=${Uri.encode(seedPlace.en)}"
        } else {
            base
        }
    }

    fun similarCompareRoute(groupKey: String, photoId: Long): String =
        "similar/${Uri.encode(groupKey)}/$photoId"

    fun contactSheetRoute(dayKey: String): String = if (dayKey == CONTACT_SHEET_ALL_DAYS) "contact_sheet/$dayKey" else "contact_sheet/${Uri.encode(dayKey)}"
}
