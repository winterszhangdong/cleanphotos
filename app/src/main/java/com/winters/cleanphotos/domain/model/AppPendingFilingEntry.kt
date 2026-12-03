package com.winters.cleanphotos.domain.model

data class AppPendingFilingEntry(
    val photoId: Long,
    val targetRelativePath: String,
    val targetAlbumName: String,
    val queuedAt: Long,
    val wasFavorited: Boolean = false,
    val favoritedAt: Long? = null,
)
