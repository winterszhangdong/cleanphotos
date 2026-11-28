package com.winters.cleanphotos.domain.model

/** 双语地名（纯值类型）。 */
data class PlaceName(
    val zh: String,
    val en: String,
) {
    fun localized(zh: Boolean): String = if (zh) this.zh else en
}
