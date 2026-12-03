package com.winters.cleanphotos.domain.model

object UnfiledFilterRules {
    private val chatDirectories = setOf("weixin", "wechat", "micromsg", "qq", "whatsapp", "telegram")

    fun matches(photo: PhotoItem, pendingFilingIds: Set<Long>): Boolean {
        if (photo.id in pendingFilingIds) return false
        val path = photo.relativePath?.trim('/')?.lowercase().orEmpty()
        return path.isEmpty() || path == "dcim/camera" || path.substringBefore('/') == "download" ||
            SmartFilterRules.isScreenshot(photo) || SmartFilterRules.isChatApp(photo) ||
            path.split('/').any { it in chatDirectories }
    }
}
