package com.winters.cleanphotos.domain.model

enum class CompressFailure {
    Undecodable,
    HdrNotPreserved,
    NotEnoughSpace,
    DurationMismatch,
    AlreadySmall,
    NotWorthwhile,
    Cancelled,
    Failed,
}

sealed interface CompressResult {
    data class Success(
        val created: PhotoItem,
        val originalBytes: Long = created.size ?: 0L,
        val outputBytes: Long = created.size ?: 0L,
    ) : CompressResult

    data class Failure(val reason: CompressFailure) : CompressResult
}
