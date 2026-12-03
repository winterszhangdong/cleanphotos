package com.winters.cleanphotos.domain.model

sealed interface ReviewDropTarget {
    data object Favorite : ReviewDropTarget
    data object Unfavorite : ReviewDropTarget
    data class Album(val album: PhotoAlbum) : ReviewDropTarget
    data object More : ReviewDropTarget
}

object ReviewDockRules {
    fun firstTarget(scope: ReviewScope): ReviewDropTarget = when (scope) {
        ReviewScope.AllPhotos -> ReviewDropTarget.Favorite
        ReviewScope.Favorites -> ReviewDropTarget.Unfavorite
    }

    fun targets(
        albums: List<PhotoAlbum>,
        recentlyUsed: List<PhotoAlbum>,
        dayKey: String?,
        filingLog: List<FilingRecord>,
        scope: ReviewScope,
        dayAlbumPaths: Set<String> = emptySet(),
    ): List<ReviewDropTarget> {
        val lastFiled = filingLog.groupingBy { it.relativePath }
            .fold(Long.MIN_VALUE) { latest, record -> maxOf(latest, record.filedAt) }
        val sameDay = filingLog.filter { it.dayKey == dayKey }.mapTo(dayAlbumPaths.toMutableSet()) { it.relativePath }
        val sorted = albums.sortedWith(
            compareByDescending<PhotoAlbum> { it.relativePath in sameDay }
                .thenByDescending { lastFiled[it.relativePath] ?: it.lastFiledAt ?: Long.MIN_VALUE }
                .thenByDescending { it.count }
                .thenBy { it.name }
                .thenBy { it.relativePath },
        )
        val byPath = albums.associateBy { it.relativePath }
        val pinned = recentlyUsed.map { byPath[it.relativePath] ?: it }
        val featured = (pinned + sorted).distinctBy { it.relativePath }.take(3)
        return listOf(firstTarget(scope)) + featured.map { ReviewDropTarget.Album(it) } + ReviewDropTarget.More
    }
}
