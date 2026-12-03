package com.winters.cleanphotos.domain.model

enum class PhotoActionType {
    /** 收藏照片（AllPhotos scope 下滑） */
    Favorite,
    /** 取消收藏（Favorites scope 下滑） */
    Unfavorite,
    /** 加入待写入相册队列（下滑） */
    FileToAlbum,
    /** 移入垃圾桶（上滑） */
    MoveToTrash
}
