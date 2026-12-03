package com.winters.cleanphotos.feature.review

import com.winters.cleanphotos.core.text.UiText
import com.winters.cleanphotos.domain.model.DaySummary
import com.winters.cleanphotos.domain.model.PhotoAlbum
import com.winters.cleanphotos.domain.model.ReviewDropTarget
import com.winters.cleanphotos.domain.model.PhotoActionType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PlaybackTarget
import com.winters.cleanphotos.domain.model.RandomDayContext
import com.winters.cleanphotos.domain.model.ReviewPage
import com.winters.cleanphotos.domain.model.ReviewScope
import com.winters.cleanphotos.domain.model.SessionDayProgress

const val REVIEW_UNDO_DURATION_MS = 2500L

/** 撤回胶囊。 [version] 是这次操作的单调序号，失败回滚只认它。[deadlineUptimeMillis] 是单调时钟上的到期时刻。 */
data class UndoInfo(
    val seq: Long,
    val photo: PhotoItem,
    val type: PhotoActionType,
    val title: UiText,
    val subtitle: UiText,
    val version: Long,
    val deadlineUptimeMillis: Long,
    /** 压缩成功后的撤回只恢复原片，不把清理页拉回原片。 */
    val keepPage: Boolean = false,
)

/** 清理页上队列压缩的展示状态。进度更新不重建会话序列。 */
data class ReviewCompressUi(
    val activeSourceId: Long? = null,
    val queuedIds: Set<Long> = emptySet(),
    val running: Boolean = false,
    val progressPercent: Int = 0,
)

data class ReviewUiState(
    val isLoading: Boolean = true,
    val scope: ReviewScope = ReviewScope.AllPhotos,
    /** 翻页序列：还没移走的照片 + 小结插页，按会话顺序。 */
    val pages: List<ReviewPage> = emptyList(),
    val currentKey: String? = null,
    /** 当前页及左右相邻页各自作为「当前」时的当天进度（UI 本地先切页时不必等下一帧）。 */
    val progress: Map<String, SessionDayProgress> = emptyMap(),
    /** 序列里小结插页的内容，按 dayKey。 */
    val summaries: Map<String, DaySummary> = emptyMap(),
    val showTutorial: Boolean = false,
    val undo: UndoInfo? = null,
    val errorMessage: UiText? = null,
    /** 会话没能建立：提示后返回入口页（否则只剩一块没有返回按钮的黑屏）。 */
    val loadFailed: Boolean = false,
    /** 照片全部处理完且没有小结：回到入口页。 */
    val isCompleted: Boolean = false,
    /** 失败把照片还回有效页时递增。没变就不是恢复，不能拿旧 key 把刚滑走的末张拉回来。 */
    val restoreEpoch: Long = 0,
    /** 当前页可播放的视频或动态照片。静态图为 null。 */
    val playback: PlaybackTarget? = null,
    /** 这次进入清理页的静音。默认静音，不写入 DataStore。 */
    val playbackMuted: Boolean = true,
    val compress: ReviewCompressUi = ReviewCompressUi(),
    /** 「随机一天」单日清理上下文；普通清理会话为 null。 */
    val randomDay: RandomDayContext? = null,
    val dockTargets: List<ReviewDropTarget> = emptyList(),
    val defaultDropTarget: ReviewDropTarget = ReviewDropTarget.Favorite,
    val allAlbums: List<PhotoAlbum> = emptyList(),
)
