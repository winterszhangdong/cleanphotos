package com.winters.cleanphotos.feature.compress

import com.winters.cleanphotos.TestPhotoData
import com.winters.cleanphotos.domain.model.CompressFailure
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.repository.TranscodeProduct
import com.winters.cleanphotos.domain.repository.VideoInspectResult
import com.winters.cleanphotos.domain.repository.VideoTranscoder
import com.winters.cleanphotos.domain.usecase.CompressVideoUseCase
import com.winters.cleanphotos.fake.FakePhotoRepository
import com.winters.cleanphotos.fake.FakeReviewRepository
import com.winters.cleanphotos.fake.FakeSeenStateRepository
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class VideoCompressQueueTest {

    @Test
    fun `串行排队且去重，跳过非视频和垃圾桶项`() {
        val dispatcher = StandardTestDispatcher()
        runTest(dispatcher) {
            val v1 = video(1L)
            val v2 = video(2L)
            val img = TestPhotoData.createTestPhoto(3L).copy(mediaType = MediaType.Image)
            val trashed = video(4L).copy(isTrashed = true)
            val transcoder = QueueFakeTranscoder()
            val host = FakeForegroundHost()
            val (controller, appScope) = createController(dispatcher, transcoder, host)
            try {
                controller.enqueue(listOf(v1, v1, v2, img, trashed), CompressVideoPlan.Preset.Compact, CompressOrigin.Batch)
                advanceUntilIdle()

                assertEquals(listOf(1L, 2L), transcoder.executedIds)
                assertEquals(listOf(CompressVideoPlan.Preset.Compact, CompressVideoPlan.Preset.Compact), transcoder.executedPresets)
                assertFalse(controller.state.value.isRunning)
                val banner = controller.state.value.completionBanner
                assertNotNull(banner)
                assertEquals(2, banner?.succeededCount)
                assertEquals(1, host.shutdownCount)
            } finally {
                appScope.cancel()
            }
        }
    }

    @Test
    fun `取消当前项自动继续下一条，移除等待项只删未开始项，停止剩余清空等待队列`() {
        val scheduler = TestCoroutineScheduler()
        val dispatcher = StandardTestDispatcher(scheduler)
        runTest(dispatcher) {
            val v1 = video(1L)
            val v2 = video(2L)
            val v3 = video(3L)
            val v4 = video(4L)
            val transcoder = QueueFakeTranscoder()
            transcoder.gates[1L] = CompletableDeferred()
            transcoder.gates[3L] = CompletableDeferred()
            val host = FakeForegroundHost()
            val (controller, appScope) = createController(dispatcher, transcoder, host)
            try {
                controller.enqueue(listOf(v1, v2, v3, v4), CompressVideoPlan.Preset.Clear, CompressOrigin.Batch)
                scheduler.runCurrent()

                assertEquals(1L, controller.state.value.activeSourceId)
                assertEquals(listOf(2L, 3L, 4L), controller.state.value.pendingEntries.map { it.photo.id })

                controller.removePending(2L)
                assertEquals(listOf(3L, 4L), controller.state.value.pendingEntries.map { it.photo.id })

                controller.cancelCurrent()
                scheduler.runCurrent()

                val firstStatus = controller.state.value.entries.first { it.photo.id == 1L }.status
                assertTrue(firstStatus is CompressQueueStatus.Cancelled)
                assertEquals(3L, controller.state.value.activeSourceId)

                controller.stopRemaining()
                advanceUntilIdle()

                assertFalse(controller.state.value.isRunning)
                assertFalse(controller.state.value.entries.any { it.status is CompressQueueStatus.Pending })
                assertEquals(1, host.shutdownCount)
            } finally {
                appScope.cancel()
            }
        }
    }

    @Test
    fun `清理页停留单条完成无感采纳不弹底栏横幅，滑走完成则弹闭环横幅`() {
        val dispatcher = StandardTestDispatcher()
        runTest(dispatcher) {
            val v1 = video(10L)
            val v2 = video(20L)
            val transcoder = QueueFakeTranscoder()
            val (controller, appScope) = createController(dispatcher, transcoder, FakeForegroundHost())
            try {
                controller.setReviewFocusedPhoto(10L)
                controller.enqueue(listOf(v1), CompressVideoPlan.Preset.Clear, CompressOrigin.Review)
                advanceUntilIdle()

                assertNull(controller.state.value.completionBanner)
                assertEquals(10L, controller.state.value.lastAdoption?.sourcePhoto?.id)

                controller.setReviewFocusedPhoto(99L)
                controller.enqueue(listOf(v2), CompressVideoPlan.Preset.Clear, CompressOrigin.Review)
                advanceUntilIdle()

                val banner = controller.state.value.completionBanner
                assertNotNull(banner)
                assertEquals(true, banner?.isSingle)
                assertEquals(20L, banner?.sourceId)

                // 若 UI 稍后确认已原位采纳，也清掉横幅
                controller.markAdoptedInReview(20L)
                assertNull(controller.state.value.completionBanner)
            } finally {
                appScope.cancel()
            }
        }
    }

    @Test
    fun `批量中有省不出空间条目计入跳过条数，全跳过时发出错误提示`() {
        val dispatcher = StandardTestDispatcher()
        runTest(dispatcher) {
            val v1 = video(11L)
            val v2 = video(12L)
            val transcoder = QueueFakeTranscoder()
            transcoder.products[12L] = TranscodeProduct.Encoded(
                token = "tok12",
                outputDurationMs = 10_000,
                originalDurationMs = 10_000,
                originalBytes = 10_000_000L,
                outputBytes = 9_000_000L,
            )
            val (controller, appScope) = createController(dispatcher, transcoder, FakeForegroundHost())
            try {
                controller.enqueue(listOf(v1, v2), CompressVideoPlan.Preset.Clear, CompressOrigin.Batch)
                advanceUntilIdle()

                val banner = controller.state.value.completionBanner
                assertNotNull(banner)
                assertEquals(1, banner?.succeededCount)
                assertEquals(1, banner?.skippedCount)
                assertNull(controller.state.value.lastError)

                // 单条或全部省不出空间 -> 发错误提示、不弹完成横幅
                transcoder.products[11L] = TranscodeProduct.Encoded(
                    token = "tok11",
                    outputDurationMs = 10_000,
                    originalDurationMs = 10_000,
                    originalBytes = 10_000_000L,
                    outputBytes = 9_500_000L,
                )
                controller.dismissBanner()
                controller.enqueue(listOf(v1, v2), CompressVideoPlan.Preset.Clear, CompressOrigin.Batch)
                advanceUntilIdle()

                assertNull(controller.state.value.completionBanner)
                assertEquals(CompressFailure.NotWorthwhile, controller.state.value.lastError?.reason)
            } finally {
                appScope.cancel()
            }
        }
    }

    private fun createController(
        dispatcher: kotlinx.coroutines.CoroutineDispatcher,
        transcoder: QueueFakeTranscoder,
        host: FakeForegroundHost,
    ): Pair<ForegroundVideoCompressController, CoroutineScope> {
        val useCase = CompressVideoUseCase(
            transcoder = transcoder,
            reviewRepository = FakeReviewRepository(),
            seenStateRepository = FakeSeenStateRepository(),
            photoRepository = FakePhotoRepository(),
        )
        val appScope = CoroutineScope(SupervisorJob() + dispatcher)
        lateinit var controller: ForegroundVideoCompressController
        controller = ForegroundVideoCompressController(
            appScope = appScope,
            compressVideo = useCase,
            videoTranscoder = transcoder,
            startForegroundService = { controller.attach(host) },
        )
        return controller to appScope
    }

    private fun video(id: Long) = TestPhotoData.createTestPhoto(id = id).copy(
        mediaType = MediaType.Video,
        displayName = "clip_$id.mp4",
        size = 10_000_000L,
        durationMs = 10_000L,
    )

    private class FakeForegroundHost : CompressForegroundHost {
        var shutdownCount = 0
        override fun showProgress(index: Int, total: Int, percent: Int) = Unit
        override fun shutdown() {
            shutdownCount++
        }
    }

    private class QueueFakeTranscoder : VideoTranscoder {
        val executedIds = mutableListOf<Long>()
        val executedPresets = mutableListOf<CompressVideoPlan.Preset>()
        val gates = mutableMapOf<Long, CompletableDeferred<Unit>>()
        val products = mutableMapOf<Long, TranscodeProduct>()

        override suspend fun inspect(photo: PhotoItem): VideoInspectResult = VideoInspectResult(photo, null)

        override suspend fun execute(
            photo: PhotoItem,
            preset: CompressVideoPlan.Preset,
            onProgress: (Int) -> Unit,
        ): TranscodeProduct {
            executedIds += photo.id
            executedPresets += preset
            onProgress(50)
            gates[photo.id]?.await()
            onProgress(100)
            return products[photo.id] ?: TranscodeProduct.Encoded(
                token = "tok_${photo.id}",
                outputDurationMs = 10_000L,
                originalDurationMs = 10_000L,
                originalBytes = 10_000_000L,
                outputBytes = 3_000_000L,
            )
        }

        override suspend fun publish(token: String): PhotoItem {
            val id = token.substringAfterLast('_').toLongOrNull() ?: 999L
            return TestPhotoData.createTestPhoto(id = 1000L + id).copy(
                mediaType = MediaType.Video,
                displayName = "clip_${id}_1080p.mp4",
                size = 3_000_000L,
                durationMs = 10_000L,
            )
        }

        override suspend fun discard(token: String) = Unit
        override suspend fun removePublished(photo: PhotoItem) = Unit
    }
}
