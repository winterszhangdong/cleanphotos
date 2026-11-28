package com.winters.cleanphotos.domain.model

import java.time.LocalDate

/** 供「随机一天」候选构建的纯输入结构（无 Android / MediaStore 依赖，可单测）。 */
data class RandomDayPhotoInput(
    val id: Long,
    val dayKey: String,
    val dateTakenMs: Long,
    val date: LocalDate,
    val isUnseen: Boolean,
    val isVideo: Boolean,
    val isScreenshot: Boolean,
    val isChat: Boolean,
)

/** 候选的一天（已按拍摄时间正序排好；含封面 3 格与构成统计）。 */
data class RandomDayCandidate(
    val dayKey: String,
    val date: LocalDate,
    /** 当天全部可见项 id（时间正序，从早到晚；同时间戳按 id 升序稳定排序）。 */
    val orderedPhotoIds: List<Long>,
    /** 封皮 35mm 胶片条展示的最多 3 张照片（优先挑非截图/聊天图的实拍早/午/晚）。 */
    val coverPhotoIds: List<Long>,
    /** 封皮暗房环境光种子图（优先中间一格）。 */
    val glowPhotoId: Long?,
    val totalCount: Int,
    val videoCount: Int,
    val screenshotCount: Int,
    val chatCount: Int,
    val realPhotoCount: Int,
    val unseenCount: Int,
)

/** 照片页「全部 · 日期分组」顶部的一次性迷你灯箱引导卡数据模型。 */
data class RandomDayInviteBanner(
    val candidate: RandomDayCandidate,
    val coverItems: List<PhotoItem?>,
    val place: PlaceName?,
)
