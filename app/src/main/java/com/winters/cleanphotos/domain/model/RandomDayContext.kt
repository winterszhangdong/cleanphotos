package com.winters.cleanphotos.domain.model

/** 「随机一天」单日清理会话上下文（用于清理页日期显示、换一天与日结文案）。 */
data class RandomDayContext(
    val dayKey: String,
    val relativeAge: String,
    val placeName: String?,
    val remainingUnseenDays: Int,
)
