package com.winters.cleanphotos.feature.compress

import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.content.ContextCompat
import com.winters.cleanphotos.core.coroutines.ApplicationScope
import com.winters.cleanphotos.domain.model.CompressFailure
import com.winters.cleanphotos.domain.model.CompressResult
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.repository.VideoInspectResult
import com.winters.cleanphotos.domain.repository.VideoTranscoder
import com.winters.cleanphotos.domain.usecase.CompressVideoUseCase
import dagger.hilt.android.qualifiers.ApplicationContext
import java.util.concurrent.atomic.AtomicBoolean
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

internal interface CompressForegroundHost {
    fun showProgress(index: Int, total: Int, percent: Int)
    fun shutdown()
}

enum class CompressOrigin {
    Review,
    Batch,
}

sealed interface CompressQueueStatus {
    data object Pending : CompressQueueStatus
    data class Running(val percent: Int) : CompressQueueStatus
    data class Succeeded(
        val created: PhotoItem,
        val originalBytes: Long,
        val outputBytes: Long,
    ) : CompressQueueStatus
    data class Failed(val reason: CompressFailure) : CompressQueueStatus
    data object Cancelled : CompressQueueStatus
}

data class CompressQueueEntry(
    val photo: PhotoItem,
    val preset: CompressVideoPlan.Preset,
    val origin: CompressOrigin,
    val status: CompressQueueStatus,
)

data class CompressAdoptionEvent(
    val generation: Long,
    val sourcePhoto: PhotoItem,
    val created: PhotoItem,
    val originalBytes: Long,
    val outputBytes: Long,
)

data class CompressCompletionBanner(
    val generation: Long,
    val isSingle: Boolean,
    val succeededCount: Int,
    val skippedCount: Int,
    val totalOriginalBytes: Long,
    val totalOutputBytes: Long,
    val sampleId: Long?,
    val sourceId: Long? = null,
) {
    val savedBytes: Long
        get() = (totalOriginalBytes - totalOutputBytes).coerceAtLeast(0L)
}

data class CompressErrorEvent(
    val generation: Long,
    val reason: CompressFailure,
    val isBatch: Boolean,
)

data class VideoCompressQueueState(
    val entries: List<CompressQueueEntry> = emptyList(),
    val drawerOpen: Boolean = false,
    val lastAdoption: CompressAdoptionEvent? = null,
    val completionBanner: CompressCompletionBanner? = null,
    val lastError: CompressErrorEvent? = null,
) {
    val currentEntry: CompressQueueEntry?
        get() = entries.firstOrNull { it.status is CompressQueueStatus.Running }

    val pendingEntries: List<CompressQueueEntry>
        get() = entries.filter { it.status is CompressQueueStatus.Pending }

    val completedEntries: List<CompressQueueEntry>
        get() = entries.filter {
            it.status is CompressQueueStatus.Succeeded ||
                it.status is CompressQueueStatus.Failed ||
                it.status is CompressQueueStatus.Cancelled
        }

    val isRunning: Boolean
        get() = currentEntry != null || pendingEntries.isNotEmpty()

    val activeSourceId: Long?
        get() = currentEntry?.photo?.id

    val currentPercent: Int
        get() = (currentEntry?.status as? CompressQueueStatus.Running)?.percent ?: 0

    val currentIndex: Int
        get() = if (entries.isEmpty()) 0 else (completedEntries.size + if (currentEntry != null) 1 else 0).coerceAtLeast(1)

    val totalCount: Int
        get() = entries.size

    fun containsActive(photoId: Long): Boolean =
        entries.any {
            it.photo.id == photoId &&
                (it.status is CompressQueueStatus.Pending || it.status is CompressQueueStatus.Running)
        }

    fun activePercentFor(photoId: Long): Int? =
        (entries.firstOrNull { it.photo.id == photoId && it.status is CompressQueueStatus.Running }?.status
            as? CompressQueueStatus.Running)?.percent
}

interface VideoCompressController {
    val state: StateFlow<VideoCompressQueueState>
    suspend fun inspect(photos: List<PhotoItem>): List<VideoInspectResult>
    fun enqueue(
        photos: List<PhotoItem>,
        preset: CompressVideoPlan.Preset,
        origin: CompressOrigin,
    )
    fun openDrawer()
    fun closeDrawer()
    fun cancelCurrent()
    fun removePending(photoId: Long)
    fun stopRemaining()
    fun dismissBanner()
    fun dismissError()
    fun setReviewFocusedPhoto(photoId: Long?)
    fun markAdoptedInReview(sourceId: Long)
}

/**
 * 进程级单线程串行压缩队列。离开清理页或切出照片页不中断任务，由前台服务保活。
 */
@Singleton
class ForegroundVideoCompressController internal constructor(
    private val appScope: CoroutineScope,
    private val compressVideo: CompressVideoUseCase,
    private val videoTranscoder: VideoTranscoder,
    private val startForegroundService: () -> Unit,
) : VideoCompressController {

    @Inject
    constructor(
        @ApplicationContext context: Context,
        @ApplicationScope appScope: CoroutineScope,
        compressVideo: CompressVideoUseCase,
        videoTranscoder: VideoTranscoder,
    ) : this(
        appScope = appScope,
        compressVideo = compressVideo,
        videoTranscoder = videoTranscoder,
        startForegroundService = {
            ContextCompat.startForegroundService(context, Intent(context, VideoCompressService::class.java))
        },
    )

    private val _state = MutableStateFlow(VideoCompressQueueState())
    override val state: StateFlow<VideoCompressQueueState> = _state

    private var workerJob: Job? = null
    private var service: CompressForegroundHost? = null
    private var serviceRequested = false
    private var stopRequestedBeforeAttach = false
    private var eventGeneration = 0L
    private var focusedReviewPhotoId: Long? = null
    private var adoptedInRunIds: Set<Long> = emptySet()

    override suspend fun inspect(photos: List<PhotoItem>): List<VideoInspectResult> {
        return photos
            .filter { it.mediaType == MediaType.Video && !it.isTrashed }
            .distinctBy { it.id }
            .map { videoTranscoder.inspect(it) }
    }

    override fun enqueue(
        photos: List<PhotoItem>,
        preset: CompressVideoPlan.Preset,
        origin: CompressOrigin,
    ) {
        val candidates = photos
            .filter { it.mediaType == MediaType.Video && !it.isTrashed }
            .distinctBy { it.id }
        if (candidates.isEmpty()) return

        var shouldStartService = false
        var canLaunchDirectly = false
        _state.update { current ->
            val wasIdle = !current.isRunning
            val baseEntries = if (wasIdle) {
                adoptedInRunIds = emptySet()
                emptyList()
            } else {
                current.entries
            }
            val activeIds = baseEntries
                .filter { it.status is CompressQueueStatus.Pending || it.status is CompressQueueStatus.Running }
                .mapTo(HashSet()) { it.photo.id }
            val fresh = candidates
                .filterNot { it.id in activeIds }
                .map { CompressQueueEntry(it, preset, origin, CompressQueueStatus.Pending) }
            if (fresh.isEmpty()) return@update current

            stopRequestedBeforeAttach = false
            if (wasIdle && service == null && !serviceRequested) {
                serviceRequested = true
                shouldStartService = true
            } else if (wasIdle || workerJob?.isActive != true) {
                canLaunchDirectly = service != null || !shouldStartService
            }
            current.copy(
                entries = baseEntries + fresh,
                completionBanner = if (wasIdle) null else current.completionBanner,
                lastError = null,
            )
        }

        if (shouldStartService) {
            startForegroundService()
        } else if (canLaunchDirectly && workerJob?.isActive != true) {
            launchNextIfNeeded()
        }
    }

    override fun openDrawer() {
        _state.update { it.copy(drawerOpen = true) }
    }

    override fun closeDrawer() {
        _state.update { it.copy(drawerOpen = false) }
    }

    override fun cancelCurrent() {
        val runningId = _state.value.activeSourceId ?: return
        val activeJob = workerJob
        if (activeJob != null && activeJob.isActive) {
            activeJob.cancel()
        } else {
            updateEntryStatus(runningId, CompressQueueStatus.Cancelled)
            finishOrAdvance()
        }
    }

    override fun removePending(photoId: Long) {
        var queueBecameEmpty = false
        _state.update { current ->
            val target = current.entries.firstOrNull { it.photo.id == photoId }
            if (target == null || target.status !is CompressQueueStatus.Pending) return@update current
            val nextEntries = current.entries.filterNot { it.photo.id == photoId && it.status is CompressQueueStatus.Pending }
            queueBecameEmpty = nextEntries.none { it.status is CompressQueueStatus.Running || it.status is CompressQueueStatus.Pending }
            current.copy(
                entries = nextEntries,
                drawerOpen = if (nextEntries.isEmpty()) false else current.drawerOpen,
            )
        }
        if (queueBecameEmpty && _state.value.currentEntry == null) {
            finalizeRunIfFinished()
        }
    }

    override fun stopRemaining() {
        var hadRunning = false
        _state.update { current ->
            hadRunning = current.currentEntry != null
            if (!hadRunning && current.pendingEntries.isEmpty()) {
                stopRequestedBeforeAttach = true
                return@update current.copy(drawerOpen = false)
            }
            val kept = current.entries.filterNot { it.status is CompressQueueStatus.Pending }
            current.copy(entries = kept, drawerOpen = false)
        }
        val activeJob = workerJob
        if (activeJob != null && activeJob.isActive) {
            activeJob.cancel()
        } else if (!hadRunning) {
            stopRequestedBeforeAttach = false
            serviceRequested = false
            service?.shutdown()
            service = null
        }
    }

    override fun dismissBanner() {
        _state.update { it.copy(completionBanner = null) }
    }

    override fun dismissError() {
        _state.update { it.copy(lastError = null) }
    }

    override fun setReviewFocusedPhoto(photoId: Long?) {
        focusedReviewPhotoId = photoId
    }

    override fun markAdoptedInReview(sourceId: Long) {
        adoptedInRunIds = adoptedInRunIds + sourceId
        _state.update { current ->
            val banner = current.completionBanner
            if (banner != null && banner.isSingle && banner.sourceId == sourceId) {
                current.copy(completionBanner = null)
            } else {
                current
            }
        }
    }

    internal fun attach(host: CompressForegroundHost) {
        service = host
        serviceRequested = false
        val hasWork = _state.value.pendingEntries.isNotEmpty() || _state.value.currentEntry != null
        if (!hasWork || stopRequestedBeforeAttach) {
            stopRequestedBeforeAttach = false
            host.shutdown()
            if (service === host) service = null
            return
        }
        launchNextIfNeeded()
    }

    private fun launchNextIfNeeded() {
        if (workerJob?.isActive == true) return
        val next = _state.value.pendingEntries.firstOrNull()
        if (next == null) {
            finalizeRunIfFinished()
            return
        }

        val entryIndex = (_state.value.completedEntries.size + 1).coerceAtLeast(1)
        val totalCount = _state.value.totalCount
        updateEntryStatus(next.photo.id, CompressQueueStatus.Running(0))
        service?.showProgress(index = entryIndex, total = totalCount, percent = 0)

        var completedStatus: CompressQueueStatus? = null
        var resultFailure: CompressFailure? = null
        var succeededAdoption: CompressAdoptionEvent? = null
        val launched = appScope.launch(start = CoroutineStart.LAZY) {
            try {
                val result = compressVideo(next.photo, next.preset) { percent ->
                    _state.update { current ->
                        val updated = current.entries.map { entry ->
                            if (entry.photo.id == next.photo.id && entry.status is CompressQueueStatus.Running) {
                                entry.copy(status = CompressQueueStatus.Running(percent))
                            } else {
                                entry
                            }
                        }
                        current.copy(entries = updated)
                    }
                    val snap = _state.value
                    service?.showProgress(
                        index = snap.currentIndex,
                        total = snap.totalCount,
                        percent = percent,
                    )
                }
                when (result) {
                    is CompressResult.Success -> {
                        completedStatus = CompressQueueStatus.Succeeded(
                            created = result.created,
                            originalBytes = result.originalBytes,
                            outputBytes = result.outputBytes,
                        )
                        val gen = ++eventGeneration
                        succeededAdoption = CompressAdoptionEvent(
                            generation = gen,
                            sourcePhoto = next.photo,
                            created = result.created,
                            originalBytes = result.originalBytes,
                            outputBytes = result.outputBytes,
                        )
                        if (next.origin == CompressOrigin.Review && focusedReviewPhotoId == next.photo.id) {
                            adoptedInRunIds = adoptedInRunIds + next.photo.id
                        }
                    }
                    is CompressResult.Failure -> {
                        completedStatus = if (result.reason == CompressFailure.Cancelled) {
                            CompressQueueStatus.Cancelled
                        } else {
                            CompressQueueStatus.Failed(result.reason)
                        }
                        if (result.reason != CompressFailure.Cancelled) {
                            resultFailure = result.reason
                        }
                    }
                }
            } catch (e: CancellationException) {
                completedStatus = CompressQueueStatus.Cancelled
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "压缩失败", e)
                completedStatus = CompressQueueStatus.Failed(CompressFailure.Failed)
                resultFailure = CompressFailure.Failed
            }
        }
        workerJob = launched
        val finished = AtomicBoolean(false)
        launched.invokeOnCompletion {
            if (!finished.compareAndSet(false, true)) return@invokeOnCompletion
            val statusToApply = completedStatus ?: CompressQueueStatus.Cancelled
            updateEntryOnFinish(
                photoId = next.photo.id,
                status = statusToApply,
                adoption = succeededAdoption,
                failure = resultFailure,
            )
            if (workerJob === launched) workerJob = null
            if (appScope.isActive) {
                finishOrAdvance()
            } else {
                service?.shutdown()
                service = null
            }
        }
        launched.start()
    }

    private fun updateEntryStatus(photoId: Long, status: CompressQueueStatus) {
        _state.update { current ->
            current.copy(
                entries = current.entries.map { entry ->
                    if (entry.photo.id == photoId &&
                        (entry.status is CompressQueueStatus.Pending || entry.status is CompressQueueStatus.Running)
                    ) {
                        entry.copy(status = status)
                    } else {
                        entry
                    }
                },
            )
        }
    }

    private fun updateEntryOnFinish(
        photoId: Long,
        status: CompressQueueStatus,
        adoption: CompressAdoptionEvent?,
        failure: CompressFailure?,
    ) {
        _state.update { current ->
            val updatedEntries = current.entries.map { entry ->
                if (entry.photo.id == photoId &&
                    (entry.status is CompressQueueStatus.Running || entry.status is CompressQueueStatus.Pending)
                ) {
                    entry.copy(status = status)
                } else {
                    entry
                }
            }
            val isSingleRun = updatedEntries.size <= 1
            val shouldEmitImmediateError = failure != null && (
                isSingleRun || (failure != CompressFailure.AlreadySmall && failure != CompressFailure.NotWorthwhile)
            )
            val errorEvent = if (shouldEmitImmediateError) {
                CompressErrorEvent(
                    generation = ++eventGeneration,
                    reason = failure,
                    isBatch = !isSingleRun,
                )
            } else {
                current.lastError
            }
            current.copy(
                entries = updatedEntries,
                lastAdoption = adoption ?: current.lastAdoption,
                lastError = errorEvent,
            )
        }
    }

    private fun finishOrAdvance() {
        if (_state.value.pendingEntries.isNotEmpty()) {
            launchNextIfNeeded()
        } else {
            finalizeRunIfFinished()
        }
    }

    private fun finalizeRunIfFinished() {
        val current = _state.value
        val entries = current.entries
        val succeeded = entries.mapNotNull { entry ->
            (entry.status as? CompressQueueStatus.Succeeded)?.let { entry to it }
        }
        val skipped = entries.count { entry ->
            val reason = (entry.status as? CompressQueueStatus.Failed)?.reason
            reason == CompressFailure.AlreadySmall || reason == CompressFailure.NotWorthwhile
        }

        val banner: CompressCompletionBanner? = if (succeeded.isNotEmpty()) {
            val isSingleOriginReviewAdopted =
                entries.size == 1 &&
                    entries.first().origin == CompressOrigin.Review &&
                    entries.first().photo.id in adoptedInRunIds
            if (isSingleOriginReviewAdopted) {
                null
            } else {
                val totalOriginal = succeeded.sumOf { it.second.originalBytes }
                val totalOutput = succeeded.sumOf { it.second.outputBytes }
                val isSingleSucceeded = entries.size == 1 && succeeded.size == 1
                CompressCompletionBanner(
                    generation = ++eventGeneration,
                    isSingle = isSingleSucceeded,
                    succeededCount = succeeded.size,
                    skippedCount = skipped,
                    totalOriginalBytes = totalOriginal,
                    totalOutputBytes = totalOutput,
                    sampleId = succeeded.last().second.created.id,
                    sourceId = if (isSingleSucceeded) entries.first().photo.id else null,
                )
            }
        } else {
            null
        }

        val batchAllSkippedError: CompressErrorEvent? = if (succeeded.isEmpty() && skipped > 0 && current.lastError == null) {
            val firstSkippedReason = entries.firstNotNullOfOrNull {
                (it.status as? CompressQueueStatus.Failed)?.reason?.takeIf { reason ->
                    reason == CompressFailure.AlreadySmall || reason == CompressFailure.NotWorthwhile
                }
            }
            firstSkippedReason?.let {
                CompressErrorEvent(
                    generation = ++eventGeneration,
                    reason = it,
                    isBatch = entries.size > 1,
                )
            }
        } else {
            null
        }

        _state.update { snap ->
            snap.copy(
                drawerOpen = false,
                completionBanner = banner ?: snap.completionBanner,
                lastError = batchAllSkippedError ?: snap.lastError,
            )
        }

        serviceRequested = false
        service?.shutdown()
        service = null
    }

    private companion object {
        const val TAG = "VideoCompress"
    }
}
