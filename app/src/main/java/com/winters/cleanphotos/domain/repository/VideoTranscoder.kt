package com.winters.cleanphotos.domain.repository

import com.winters.cleanphotos.domain.model.CompressFailure
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.domain.model.PhotoItem

data class VideoInspectResult(
    val photo: PhotoItem,
    val request: CompressVideoPlan.Request?,
)

/**
 * 把单个视频转成成品并写进相册的仓库接口。
 * 临时文件路径、MediaStore 的 pending 行这类存储细节留在实现里，只传回不透明令牌。
 */
interface VideoTranscoder {
    suspend fun inspect(photo: PhotoItem): VideoInspectResult

    suspend fun execute(
        photo: PhotoItem,
        preset: CompressVideoPlan.Preset = CompressVideoPlan.Preset.Clear,
        onProgress: (Int) -> Unit = {},
    ): TranscodeProduct

    suspend fun publish(token: String): PhotoItem
    suspend fun discard(token: String)
    suspend fun removePublished(photo: PhotoItem)
}

sealed interface TranscodeProduct {
    data class Encoded(
        val token: String,
        val outputDurationMs: Long,
        val originalDurationMs: Long,
        val originalBytes: Long = 0L,
        val outputBytes: Long = 0L,
    ) : TranscodeProduct

    data class Rejected(val failure: CompressFailure) : TranscodeProduct
    data object Cancelled : TranscodeProduct
}
