package com.winters.cleanphotos.feature.allphotos

import com.winters.cleanphotos.domain.model.SystemMediaActionType
import com.winters.cleanphotos.domain.model.PhotoOperationResult
import com.winters.cleanphotos.domain.model.SystemMediaActionRequest
import com.winters.cleanphotos.fake.FakeAlbumRepository
import com.winters.cleanphotos.domain.usecase.ObservePendingFilingsUseCase
import com.winters.cleanphotos.domain.usecase.CommitPendingFilingsUseCase
import com.winters.cleanphotos.domain.usecase.DiscardPendingFilingsUseCase
import com.winters.cleanphotos.domain.usecase.PrepareAlbumMoveUseCase
import com.winters.cleanphotos.domain.model.AppPendingFilingEntry
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.coroutines.UptimeClock
import com.winters.cleanphotos.core.text.UiText
import android.app.Application
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import androidx.core.content.ContextCompat
import app.cash.turbine.test
import com.winters.cleanphotos.TestPhotoData
import com.winters.cleanphotos.fake.FakeSeenStateRepository
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PhotoSortOrder
import com.winters.cleanphotos.domain.model.PlaceName
import com.winters.cleanphotos.domain.model.ReviewScope
import com.winters.cleanphotos.domain.model.SectionHeader
import com.winters.cleanphotos.domain.model.SmartFilterRules
import com.winters.cleanphotos.domain.repository.PlaceLookupRepository
import com.winters.cleanphotos.domain.usecase.BuildPhotoSectionsUseCase
import com.winters.cleanphotos.domain.usecase.ObserveAllSeenStatsUseCase
import com.winters.cleanphotos.domain.usecase.ObserveRandomDayInviteSeenUseCase
import com.winters.cleanphotos.domain.usecase.ObserveSeenIdsUseCase
import com.winters.cleanphotos.domain.usecase.ObserveTrashSummaryUseCase
import com.winters.cleanphotos.domain.usecase.FilterPhotosUseCase
import com.winters.cleanphotos.domain.usecase.ObserveAllPhotosUseCase
import com.winters.cleanphotos.domain.usecase.ResolveDayPlaceUseCase
import com.winters.cleanphotos.domain.usecase.SetRandomDayInviteSeenUseCase
import com.winters.cleanphotos.domain.usecase.SortPhotosUseCase
import com.winters.cleanphotos.domain.usecase.StartReviewSessionUseCase
import com.winters.cleanphotos.fake.FakePhotoRepository
import com.winters.cleanphotos.fake.FakeReviewRepository
import com.winters.cleanphotos.fake.FakeUserPreferencesRepository
import com.winters.cleanphotos.domain.usecase.BatchFavoritePhotosUseCase
import com.winters.cleanphotos.domain.usecase.BatchMovePhotosToTrashUseCase
import com.winters.cleanphotos.domain.usecase.ResolveBatchFavoriteUseCase
import com.winters.cleanphotos.domain.usecase.UndoBatchActionUseCase
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.domain.repository.VideoInspectResult
import com.winters.cleanphotos.feature.compress.CompressOrigin
import com.winters.cleanphotos.feature.compress.VideoCompressController
import com.winters.cleanphotos.feature.compress.VideoCompressQueueState
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.junit.Assert.assertTrue
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.unmockkStatic
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

/**
 * AllPhotosViewModel 单元测试。
 *
 * 由于 ViewModel 继承 AndroidViewModel 且内部使用 PermissionChecker（依赖 ContextCompat），
 * 使用 MockK 模拟 ContextCompat.checkSelfPermission 来隔离 Android 依赖。
 * 同时模拟 Uri.parse 避免 Android framework 调用。
 * 使用 FakePhotoRepository 提供可控的测试数据。
 * AppSeenStateDataSource 使用 relaxed mock 模拟，因为测试不关注已看过状态。
 *
 * 需要将 Dispatchers.Main 替换为 TestDispatcher 来控制 viewModelScope 的协程执行。
 */
class AllPhotosViewModelTest {

    /** 测试用的协程调度器 */
    private val testDispatcher: TestDispatcher = StandardTestDispatcher()

    /** 撤回截止用的单调时钟。现有用例停在 0，只有过期用例往前拨。 */
    private var now = 0L

    /** Fake 仓库，提供可控的测试数据 */
    private lateinit var fakePhotoRepository: FakePhotoRepository

    /** 模拟的 AppSeenStateDataSource */
    private lateinit var mockSeenDataSource: FakeSeenStateRepository

    /** 模拟的 Application 上下文 */
    private lateinit var mockApplication: Application

    private lateinit var fakeUserPreferences: FakeUserPreferencesRepository
    private var resolvedInvitePlace: PlaceName? = PlaceName("杭州", "Hangzhou")
    private lateinit var fakeCompressController: FakeBatchCompressController

    @Before
    fun setUp() {
        fakePhotoRepository = FakePhotoRepository()
        fakeUserPreferences = FakeUserPreferencesRepository()
        resolvedInvitePlace = PlaceName("杭州", "Hangzhou")
        fakeCompressController = FakeBatchCompressController()
        mockApplication = mockk<Application>(relaxed = true)

        // AppSeenStateDataSource 使用 relaxed mock，默认返回空集合
        mockSeenDataSource = FakeSeenStateRepository()

        // 将 Main 调度器替换为测试调度器，使 viewModelScope 可控
        Dispatchers.setMain(testDispatcher)

        // Mock ContextCompat.checkSelfPermission，避免真实 Android API 调用
        mockkStatic(ContextCompat::class)
        every {
            ContextCompat.checkSelfPermission(any<Context>(), any<String>())
        } returns PackageManager.PERMISSION_GRANTED

        // Mock Uri.parse，避免真实 Android API 调用
        mockkStatic(Uri::class)
        every { Uri.parse(any()) } answers {
            mockk<Uri>(relaxed = true)
        }
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
        unmockkStatic(ContextCompat::class)
        unmockkStatic(Uri::class)
    }

    /**
     * 创建 ViewModel 实例。
     * FilterPhotosUseCase 需要传入 mockSeenDataSource。
     */
    private fun createViewModel(): AllPhotosViewModel {
        val fakePlaceRepo = object : PlaceLookupRepository {
            override suspend fun resolveDayPlace(photos: List<PhotoItem>): PlaceName? = resolvedInvitePlace
        }
        return AllPhotosViewModel(
            application = mockApplication,
            photoRepository = fakePhotoRepository,
            observeAllPhotosUseCase = ObserveAllPhotosUseCase(fakePhotoRepository),
            sortPhotosUseCase = SortPhotosUseCase(),
            filterPhotosUseCase = FilterPhotosUseCase(mockSeenDataSource),
            buildPhotoSectionsUseCase = BuildPhotoSectionsUseCase(),
            observeSeenIdsUseCase = ObserveSeenIdsUseCase(mockSeenDataSource),
            observeAllSeenStatsUseCase = ObserveAllSeenStatsUseCase(
                fakePhotoRepository, ObserveTrashSummaryUseCase(fakePhotoRepository),
            ),
            batchFavoritePhotosUseCase = BatchFavoritePhotosUseCase(ResolveBatchFavoriteUseCase(), fakeReviewRepository, mockSeenDataSource),
            batchMovePhotosToTrashUseCase = BatchMovePhotosToTrashUseCase(fakeReviewRepository, mockSeenDataSource),
            undoBatchActionUseCase = UndoBatchActionUseCase(fakeReviewRepository),
            observeRandomDayInviteSeenUseCase = ObserveRandomDayInviteSeenUseCase(fakeUserPreferences),
            setRandomDayInviteSeenUseCase = SetRandomDayInviteSeenUseCase(fakeUserPreferences),
            resolveDayPlaceUseCase = ResolveDayPlaceUseCase(fakePlaceRepo),
            videoCompressController = fakeCompressController,
            uptimeClock = UptimeClock { now },
            computeDispatcher = testDispatcher,
            observePendingFilings = ObservePendingFilingsUseCase(fakeAlbumRepository),
            prepareAlbumMove = PrepareAlbumMoveUseCase(fakeAlbumRepository),
            commitPendingFilings = CommitPendingFilingsUseCase(fakeAlbumRepository),
            discardPendingFilings = DiscardPendingFilingsUseCase(fakeAlbumRepository),
        )
    }

    private val fakeAlbumRepository = FakeAlbumRepository()
    private val fakeReviewRepository = FakeReviewRepository()

    // ====== 多选 ======

    @Test
    fun `长按进入多选_点按切换_取消到一张不剩退出`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(5))
        val vm = createViewModel(); advanceUntilIdle()
        vm.onLongPressPhoto(2L)
        assertEquals(setOf(2L), vm.selection.value.selectedIds)
        assertTrue(vm.selection.value.isSelecting)
        vm.onToggleSelection(3L)
        assertEquals(setOf(2L, 3L), vm.selection.value.selectedIds)
        vm.onToggleSelection(2L); vm.onToggleSelection(3L)
        assertFalse(vm.selection.value.isSelecting)
    }

    @Test
    fun `返回或叉号退出多选`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(5))
        val vm = createViewModel(); advanceUntilIdle()
        vm.onLongPressPhoto(1L); vm.onToggleSelection(4L)
        vm.onExitSelection()
        assertFalse(vm.selection.value.isSelecting)
    }

    @Test
    fun `拖选_长按前已选并上起点到当前格的区间`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(8))
        val vm = createViewModel(); advanceUntilIdle()
        val order = vm.uiState.value.sections.flatMap { it.photos }.map { it.id }
        vm.onLongPressPhoto(order[6])
        vm.onLongPressPhoto(order[1])
        vm.onDragSelect(order[1], order[3])
        assertEquals(setOf(order[6], order[1], order[2], order[3]), vm.selection.value.selectedIds)
        // 往回拖：区间收窄，长按前已选的仍在
        vm.onDragSelect(order[1], order[1])
        assertEquals(setOf(order[6], order[1]), vm.selection.value.selectedIds)
    }

    @Test
    fun `多选外直接横滑_不进入多选模式`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(4))
        val vm = createViewModel(); advanceUntilIdle()
        val order = vm.uiState.value.sections.flatMap { it.photos }.map { it.id }

        assertFalse(vm.onStartSwipeSelect(order[0]))
        assertFalse(vm.selection.value.isSelecting)
    }

    @Test
    fun `多选态直接横滑_从未选格起拖加选并支持回拉`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(8))
        val vm = createViewModel(); advanceUntilIdle()
        val order = vm.uiState.value.sections.flatMap { it.photos }.map { it.id }

        vm.onLongPressPhoto(order[6])
        assertTrue(vm.onStartSwipeSelect(order[1]))
        vm.onDragSelect(order[1], order[3])
        assertEquals(setOf(order[6], order[1], order[2], order[3]), vm.selection.value.selectedIds)

        // 往回拖到起拖格，拖前已选的 order[6] 保留
        vm.onDragSelect(order[1], order[1])
        assertEquals(setOf(order[6], order[1]), vm.selection.value.selectedIds)

        vm.onDragSelectEnd()
        assertTrue(vm.selection.value.isSelecting)
        assertEquals(setOf(order[6], order[1]), vm.selection.value.selectedIds)
    }

    @Test
    fun `多选态直接横滑_从已选格起拖反选并支持拖空后回拉恢复`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(6))
        val vm = createViewModel(); advanceUntilIdle()
        val order = vm.uiState.value.sections.flatMap { it.photos }.map { it.id }

        vm.onLongPressPhoto(order[1])
        vm.onDragSelect(order[1], order[3])
        assertEquals(setOf(order[1], order[2], order[3]), vm.selection.value.selectedIds)

        assertTrue(vm.onStartSwipeSelect(order[1]))
        vm.onDragSelect(order[1], order[3])
        assertEquals(emptySet<Long>(), vm.selection.value.selectedIds)
        assertTrue("拖选中临时为空仍需保持多选态以支持回拉", vm.selection.value.isSelecting)

        // 回拉缩窄反选区间，order[3] 恢复选中
        vm.onDragSelect(order[1], order[2])
        assertEquals(setOf(order[3]), vm.selection.value.selectedIds)

        vm.onDragSelectEnd()
        assertTrue(vm.selection.value.isSelecting)
        assertEquals(setOf(order[3]), vm.selection.value.selectedIds)
    }

    @Test
    fun `多选态直接横滑_全部反选后松手退出多选模式`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(4))
        val vm = createViewModel(); advanceUntilIdle()
        val order = vm.uiState.value.sections.flatMap { it.photos }.map { it.id }

        vm.onLongPressPhoto(order[1])
        vm.onDragSelect(order[1], order[2])
        assertTrue(vm.onStartSwipeSelect(order[1]))
        vm.onDragSelect(order[1], order[2])
        assertTrue(vm.selection.value.isSelecting)

        vm.onDragSelectEnd()
        assertFalse(vm.selection.value.isSelecting)
        assertEquals(emptySet<Long>(), vm.selection.value.selectedIds)
    }

    @Test
    fun `长按没生效或退出多选后_旧起点的拖选回调被忽略`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(8))
        val vm = createViewModel(); advanceUntilIdle()
        val order = vm.uiState.value.sections.flatMap { it.photos }.map { it.id }
        assertTrue(vm.onLongPressPhoto(order[0]))
        vm.onDragSelect(order[0], order[2])
        vm.onExitSelection()
        // 退出后同一手势残留的拖动回调：不能用旧的起点集合重新选中
        vm.onDragSelect(order[0], order[4])
        assertFalse(vm.selection.value.isSelecting)
        // 不在列表里的照片长按不生效，返回 false
        assertFalse(vm.onLongPressPhoto(999L))
        vm.onDragSelect(999L, order[3])
        assertFalse(vm.selection.value.isSelecting)
    }

    @Test
    fun `全选这一天_再点取消这一天`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createMultiDateTestPhotos())
        val vm = createViewModel(); advanceUntilIdle()
        val day = vm.uiState.value.sections.first { it.photos.size > 1 }
        val other = vm.uiState.value.sections.first { it.dayKey != day.dayKey }
        vm.onLongPressPhoto(other.photos.first().id)
        vm.onToggleDay(day.dayKey)
        assertEquals(day.selectableIds.toSet() + other.photos.first().id, vm.selection.value.selectedIds)
        vm.onToggleDay(day.dayKey)
        assertEquals(setOf(other.photos.first().id), vm.selection.value.selectedIds)
    }

    @Test
    fun `混合收藏_按钮显示收藏_撤回胶囊写实际张数并退出多选`() = runTest(testDispatcher) {
        val photos = listOf(
            TestPhotoData.createTestPhoto(1, isFavorite = true),
            TestPhotoData.createTestPhoto(2),
            TestPhotoData.createTestPhoto(3),
        )
        fakePhotoRepository.setPhotos(photos)
        val vm = createViewModel(); advanceUntilIdle()
        vm.onLongPressPhoto(1L); vm.onToggleSelection(2L); vm.onToggleSelection(3L)
        assertFalse(vm.selection.value.allSelectedFavorite)
        vm.onBatchFavorite(); advanceUntilIdle()
        val undo = vm.selection.value.undo!!
        assertEquals(UiText.Plural(R.plurals.batch_undo_favorite, 2), undo.title)
        assertFalse(vm.selection.value.isSelecting)
        assertEquals(setOf(1L, 2L, 3L), mockSeenDataSource.seenIds.value)
        vm.onUndoBatch(); advanceUntilIdle()
        assertEquals(listOf("favorite" to setOf(2L, 3L), "unfavorite" to setOf(2L, 3L)), fakeReviewRepository.batchCalls.map { it.first to it.second.toSet() })
        assertNull(vm.selection.value.undo)
    }

    @Test
    fun `全部已收藏_变成取消收藏`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(listOf(TestPhotoData.createTestPhoto(1, isFavorite = true), TestPhotoData.createTestPhoto(2, isFavorite = true)))
        val vm = createViewModel(); advanceUntilIdle()
        vm.onLongPressPhoto(1L); vm.onToggleSelection(2L)
        assertTrue(vm.selection.value.allSelectedFavorite)
        vm.onBatchFavorite(); advanceUntilIdle()
        assertEquals(UiText.Plural(R.plurals.batch_undo_unfavorite, 2), vm.selection.value.undo!!.title)
    }

    @Test
    fun `移入垃圾桶_含收藏全部移走_撤回整批恢复`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(listOf(TestPhotoData.createTestPhoto(1, isFavorite = true), TestPhotoData.createTestPhoto(2)))
        val vm = createViewModel(); advanceUntilIdle()
        vm.onLongPressPhoto(1L); vm.onToggleSelection(2L)
        vm.onBatchMoveToTrash(); advanceUntilIdle()
        assertEquals(UiText.Plural(R.plurals.batch_undo_trash, 2), vm.selection.value.undo!!.title)
        vm.onUndoBatch(); advanceUntilIdle()
        assertEquals(listOf("trash" to setOf(1L, 2L), "restore" to setOf(1L, 2L)), fakeReviewRepository.batchCalls.map { it.first to it.second.toSet() })
    }

    @Test
    fun `照片从列表消失时选中集合跟着收缩_清空即退出`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(3))
        val vm = createViewModel(); advanceUntilIdle()
        vm.onLongPressPhoto(1L); vm.onToggleSelection(2L)
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(3).filter { it.id == 3L })
        advanceUntilIdle()
        assertFalse(vm.selection.value.isSelecting)
    }

    @Test
    fun `撤回胶囊过期只清掉同一序号`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(3))
        val vm = createViewModel(); advanceUntilIdle()
        vm.onLongPressPhoto(1L); vm.onBatchFavorite(); advanceUntilIdle()
        val seq = vm.selection.value.undo!!.seq
        vm.onUndoExpired(seq - 1)
        assertEquals(seq, vm.selection.value.undo?.seq)
        vm.onUndoExpired(seq)
        assertNull(vm.selection.value.undo)
    }

    @Test
    fun `过了截止时间再撤回批量操作不会调用仓库`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(3))
        val vm = createViewModel(); advanceUntilIdle()
        vm.onLongPressPhoto(1L); vm.onBatchFavorite(); advanceUntilIdle()
        val calls = fakeReviewRepository.batchCalls.size
        now = vm.selection.value.undo!!.deadlineUptimeMillis
        vm.onUndoBatch(); advanceUntilIdle()
        assertNull(vm.selection.value.undo)
        assertEquals(calls, fakeReviewRepository.batchCalls.size)
    }

    // ====== 测试用例 ======

    @Test
    fun `初始化后_有权限时_加载照片并显示日期分组`() = runTest(testDispatcher) {
        // 准备：预设 3 个不同日期的照片（共 14 张）
        val photos = TestPhotoData.createMultiDateTestPhotos()
        fakePhotoRepository.setPhotos(photos)

        val viewModel = createViewModel()
        advanceUntilIdle()

        // 验证：UiState 应包含正确的日期分组数据
        assertEquals(photos.size, viewModel.uiState.value.totalCount)
        assertEquals(3, viewModel.uiState.value.sections.size)
        assertEquals(true, viewModel.uiState.value.hasPermission)
        assertNull("无错误信息", viewModel.uiState.value.errorMessage)
    }

    @Test
    fun `没有权限时_UiState显示无权限状态`() = runTest(testDispatcher) {
        // 准备：模拟无权限
        every {
            ContextCompat.checkSelfPermission(any<Context>(), any<String>())
        } returns PackageManager.PERMISSION_DENIED

        val viewModel = createViewModel()
        advanceUntilIdle()

        // 验证：UiState 应标记为无权限
        assertEquals("hasPermission 应为 false", false, viewModel.uiState.value.hasPermission)
    }

    @Test
    fun `刷新照片失败时_保留错误信息而不被combine覆盖`() = runTest(testDispatcher) {
        // 准备：设置刷新时抛异常，但预设照片数据
        // 即使 observePhotos 的 combine 发射旧数据，也不应清掉错误提示
        fakePhotoRepository.shouldThrowOnRefresh = true
        fakePhotoRepository.setPhotos(TestPhotoData.createTestPhotos(3))

        val viewModel = createViewModel()
        advanceUntilIdle()

        // 验证：错误信息应保留，允许界面显示失败提示与重试入口
        val state = viewModel.uiState.value
        assertEquals("totalCount 应等于照片数量", 3, state.totalCount)
        assertEquals("hasPermission 应为 true", true, state.hasPermission)
        assertEquals("errorMessage 应保留加载失败提示", UiText.Res(R.string.error_load_photos), state.errorMessage)
    }

    @Test
    fun `onPermissionResult授予权限后_触发刷新`() = runTest(testDispatcher) {
        // 准备：先设置为无权限状态，不预设照片
        every {
            ContextCompat.checkSelfPermission(any<Context>(), any<String>())
        } returns PackageManager.PERMISSION_DENIED

        val viewModel = createViewModel()
        advanceUntilIdle()

        // 验证初始无权限
        assertFalse("初始 hasPermission 应为 false", viewModel.uiState.value.hasPermission)

        // 授予权限并设置照片数据
        every {
            ContextCompat.checkSelfPermission(any<Context>(), any<String>())
        } returns PackageManager.PERMISSION_GRANTED

        val photos = TestPhotoData.createTestPhotos(5)
        fakePhotoRepository.setPhotos(photos)

        viewModel.onPermissionResult(granted = true)
        advanceUntilIdle()

        // 验证：刷新后 hasPermission 为 true
        val state = viewModel.uiState.value
        assertEquals("hasPermission 应为 true", true, state.hasPermission)
    }

    @Test
    fun `智能筛选数量按全部照片计算_筛选结果不含未看过滤`() = runTest(testDispatcher) {
        val min = SmartFilterRules.LARGE_FILE_MIN_BYTES
        val photos = listOf(
            TestPhotoData.createTestPhoto(1).copy(relativePath = "Pictures/Screenshots/", size = 100),
            TestPhotoData.createTestPhoto(2).copy(bucketName = "截图", size = min),
            TestPhotoData.createTestPhoto(3).copy(relativePath = "DCIM/Camera/", size = min, mediaType = MediaType.Video),
            TestPhotoData.createTestPhoto(4).copy(relativePath = "Pictures/QQ/"),
            TestPhotoData.createTestPhoto(5).copy(relativePath = "DCIM/Camera/", bucketName = "Camera", size = min - 1),
        )
        fakePhotoRepository.setPhotos(photos)
        mockSeenDataSource.seenIds.value = setOf(1L)
        val vm = createViewModel()
        advanceUntilIdle()

        val counted = vm.uiState.value
        assertEquals(5, counted.totalCount)
        assertEquals(5, counted.scopeCount)
        assertEquals(5, counted.visibleCount)

        vm.onScopeChanged(LibraryScope.Screenshots)
        advanceUntilIdle()
        val shots = vm.uiState.value
        assertEquals(LibraryScope.Screenshots, shots.scope)
        assertEquals(listOf(2L, 1L), shots.sections.flatMap { it.photos }.map { it.id })
        assertEquals(2, shots.scopeCount)
        assertEquals(2, shots.visibleCount)
        assertEquals(100L + min, shots.visibleBytes)

        vm.onShowUnseenChanged(true)
        advanceUntilIdle()
        val unseenShots = vm.uiState.value
        assertEquals(listOf(2L), unseenShots.sections.flatMap { it.photos }.map { it.id })
        assertEquals(2, unseenShots.scopeCount)
        assertEquals(1, unseenShots.visibleCount)
        assertEquals(min, unseenShots.visibleBytes)

        vm.onScopeChanged(LibraryScope.LargeFiles)
        advanceUntilIdle()
        val large = vm.uiState.value
        assertEquals(listOf(3L, 2L), large.sections.flatMap { it.photos }.map { it.id })
        assertEquals(min + min, large.visibleBytes)

        vm.onScopeChanged(LibraryScope.ChatApps)
        advanceUntilIdle()
        val chat = vm.uiState.value
        assertEquals(listOf(4L), chat.sections.flatMap { it.photos }.map { it.id })
        assertEquals(TestPhotoData.createTestPhoto(4).size ?: 0L, chat.visibleBytes)

        vm.onScopeChanged(LibraryScope.Similar)
        advanceUntilIdle()
        val similar = vm.uiState.value
        assertEquals("相似不吃只看没看过", 5, similar.visibleCount)
        assertEquals(5, similar.scopeCount)

        vm.onScopeChanged(LibraryScope.All)
        vm.onShowUnseenChanged(false)
        advanceUntilIdle()
        assertEquals(LibraryScope.All, vm.uiState.value.scope)
        assertEquals(5, vm.uiState.value.visibleCount)
    }

    @Test
    fun `副文字大小合计把 null 记成 0`() = runTest(testDispatcher) {
        val photos = listOf(
            TestPhotoData.createTestPhoto(1).copy(relativePath = "Pictures/Screenshots/", size = null),
            TestPhotoData.createTestPhoto(2).copy(relativePath = "Pictures/Screenshots/", size = 20L),
        )
        fakePhotoRepository.setPhotos(photos)
        val vm = createViewModel()
        advanceUntilIdle()
        vm.onScopeChanged(LibraryScope.Screenshots)
        advanceUntilIdle()
        assertEquals(20L, vm.uiState.value.visibleBytes)
        assertEquals(2, vm.uiState.value.visibleCount)
    }

    @Test
    fun `那年今天按钮_数量为0且未选中时隐藏_选中时仍显示`() {
        val hidden = AllPhotosUiState(onThisDayCount = 0, scope = LibraryScope.All)
        assertFalse(hidden.showOnThisDay)
        assertTrue(hidden.copy(scope = LibraryScope.OnThisDay).showOnThisDay)
        assertTrue(hidden.copy(onThisDayCount = 2).showOnThisDay)
    }

    @Test
    fun `那年今天数量按全部照片计算_已看过仍计入_筛选只留命中项`() = runTest(testDispatcher) {
        val zone = java.time.ZoneId.systemDefault()
        val today = java.time.LocalDate.now(zone)
        fun at(date: java.time.LocalDate) = date.atStartOfDay(zone).toInstant().toEpochMilli()
        val photos = listOf(
            TestPhotoData.createTestPhoto(1).copy(dateTaken = at(previousSameDay(today, 1))),
            TestPhotoData.createTestPhoto(2).copy(dateTaken = at(previousSameDay(today, 2)), mediaType = MediaType.Video),
            TestPhotoData.createTestPhoto(3).copy(dateTaken = at(today)),
            TestPhotoData.createTestPhoto(4).copy(dateTaken = at(today.minusDays(3))),
            TestPhotoData.createTestPhoto(5).copy(dateTaken = 0L),
        )
        fakePhotoRepository.setPhotos(photos)
        mockSeenDataSource.seenIds.value = setOf(1L)
        val vm = createViewModel()
        advanceUntilIdle()

        val counted = vm.uiState.value
        assertEquals(2, counted.onThisDayCount)
        assertTrue(counted.showOnThisDay)
        assertEquals(5, counted.totalCount)

        vm.onScopeChanged(LibraryScope.OnThisDay)
        advanceUntilIdle()
        val filtered = vm.uiState.value
        assertEquals(LibraryScope.OnThisDay, filtered.scope)
        assertEquals(listOf(1L, 2L), filtered.sections.flatMap { it.photos }.map { it.id })
        assertEquals(2, filtered.scopeCount)
        assertEquals(2, filtered.visibleCount)
        assertEquals(2, filtered.onThisDayCount)
        assertTrue(filtered.showOnThisDay)

        vm.onShowUnseenChanged(true)
        advanceUntilIdle()
        val unseen = vm.uiState.value
        assertEquals(listOf(2L), unseen.sections.flatMap { it.photos }.map { it.id })
        assertEquals(2, unseen.scopeCount)
        assertEquals(1, unseen.visibleCount)
    }

    @Test
    fun `一天三十张_全部不截断_全选和拖选都是三十张`() = runTest(testDispatcher) {
        val photos = (1L..30L).map { TestPhotoData.createTestPhoto(it, dateGroup = "2024-05-20") }
        fakePhotoRepository.setPhotos(photos)
        val vm = createViewModel(); advanceUntilIdle()
        val day = vm.uiState.value.sections.single()
        val shown = day.photos.map { it.id }
        assertEquals((30L downTo 1L).toList(), shown)
        assertEquals(emptyList<Long>(), day.overflow.map { it.id })
        assertEquals((30L downTo 1L).toList(), day.selectableIds)

        vm.onLongPressPhoto(shown.last())
        vm.onDragSelect(shown.last(), shown.first())
        assertEquals(shown.toSet(), vm.selection.value.selectedIds)

        vm.onExitSelection()
        vm.onToggleDay(day.dayKey)
        assertEquals(30, vm.selection.value.count)
        vm.onBatchMoveToTrash(); advanceUntilIdle()
        assertEquals(listOf("trash" to (30L downTo 1L).toList()), fakeReviewRepository.batchCalls)
    }

    @Test
    fun `全部视图默认日期分组_切范围留着_离开照片页才回到默认`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createMultiDateTestPhotos())
        val vm = createViewModel(); advanceUntilIdle()
        assertEquals(AllPhotosViewMode.DateGrouped, vm.uiState.value.viewMode)

        vm.onViewModeChanged(AllPhotosViewMode.Immersive)
        assertEquals(AllPhotosViewMode.Immersive, vm.uiState.value.viewMode)
        vm.onViewModeChanged(AllPhotosViewMode.Immersive)
        vm.onSortOrderChanged(PhotoSortOrder.OldestFirst)
        advanceUntilIdle()
        assertEquals(AllPhotosViewMode.Immersive, vm.uiState.value.viewMode)

        vm.onScopeChanged(LibraryScope.Screenshots)
        advanceUntilIdle()
        assertEquals(AllPhotosViewMode.Immersive, vm.uiState.value.viewMode)

        vm.onLeavePhotosPage()
        assertEquals(AllPhotosViewMode.DateGrouped, vm.uiState.value.viewMode)
        assertTrue(vm.uiState.value.expandedDays.isEmpty())
    }

    @Test
    fun `全部不展开_那年今天展开后拖选能到被挡住的格子`() = runTest(testDispatcher) {
        val zone = java.time.ZoneId.systemDefault()
        val today = java.time.LocalDate.now(zone)
        val dayA = previousSameDay(today, 1)
        val dayB = previousSameDay(today, 2)
        fun photo(id: Long, date: java.time.LocalDate) = TestPhotoData.createTestPhoto(id, date.toString()).copy(
            dateTaken = date.atStartOfDay(zone).toInstant().toEpochMilli() + id,
        )
        val photos = (1L..10L).map { photo(it, dayA) } + (11L..20L).map { photo(it, dayB) }
        fakePhotoRepository.setPhotos(photos)
        val vm = createViewModel(); advanceUntilIdle()

        val allA = vm.uiState.value.sections.single { it.dayKey == dayA.toString() }
        assertEquals((10L downTo 1L).toList(), allA.photos.map { it.id })
        assertTrue(allA.overflow.isEmpty())
        vm.onToggleDayExpanded(LibraryScope.All, dayA.toString())
        vm.onToggleDayExpanded(LibraryScope.Screenshots, dayA.toString())
        assertTrue(vm.uiState.value.expandedDays.isEmpty())
        vm.onLongPressPhoto(10L)
        vm.onDragSelect(10L, 1L)
        assertEquals((10L downTo 1L).toSet(), vm.selection.value.selectedIds)
        vm.onExitSelection()

        vm.onScopeChanged(LibraryScope.OnThisDay)
        advanceUntilIdle()
        val first = vm.uiState.value.sections.single { it.dayKey == dayA.toString() }
        val hidden = first.overflow.last().id
        assertEquals((10L downTo 3L).toList(), first.photos.map { it.id })
        assertEquals((2L downTo 1L).toList(), first.overflow.map { it.id })

        vm.onLongPressPhoto(10L)
        vm.onDragSelect(10L, hidden)
        assertEquals(setOf(10L), vm.selection.value.selectedIds)

        vm.onToggleDayExpanded(LibraryScope.Screenshots, dayA.toString())
        assertTrue(vm.uiState.value.expandedDays.isEmpty())

        vm.onToggleDayExpanded(LibraryScope.OnThisDay, dayA.toString())
        assertEquals(dayA.toString(), vm.uiState.value.expandedDays[LibraryScope.OnThisDay])
        vm.onDragSelect(10L, hidden)
        assertEquals((10L downTo 1L).toSet(), vm.selection.value.selectedIds)

        vm.onToggleDayExpanded(LibraryScope.OnThisDay, dayB.toString())
        assertEquals(mapOf(LibraryScope.OnThisDay to dayB.toString()), vm.uiState.value.expandedDays)
        vm.onToggleDayExpanded(LibraryScope.OnThisDay, dayB.toString())
        assertTrue(vm.uiState.value.expandedDays.isEmpty())
        assertEquals((10L downTo 1L).toSet(), vm.selection.value.selectedIds)

        vm.onExitSelection()
        vm.onToggleDayExpanded(LibraryScope.OnThisDay, dayA.toString())
        vm.onLeavePhotosPage()
        assertTrue(vm.uiState.value.expandedDays.isEmpty())

        vm.onToggleDayExpanded(LibraryScope.OnThisDay, dayA.toString())
        mockSeenDataSource.seenIds.value = setOf(10L, 9L, 8L)
        vm.onShowUnseenChanged(true)
        advanceUntilIdle()
        assertTrue(vm.uiState.value.expandedDays.isEmpty())
        assertTrue(vm.uiState.value.sections.single { it.dayKey == dayA.toString() }.overflow.isEmpty())
    }

    @Test
    fun `大文件按大小排序_菜单排序保留_切回后生效`() = runTest(testDispatcher) {
        val min = SmartFilterRules.LARGE_FILE_MIN_BYTES
        val photos = listOf(
            TestPhotoData.createTestPhoto(1).copy(size = min + 10, dateTaken = 3_000, dateGroup = "2024-05-20"),
            TestPhotoData.createTestPhoto(2).copy(size = min + 50, dateTaken = 1_000, dateGroup = "2024-05-18"),
            TestPhotoData.createTestPhoto(3).copy(size = 100, dateTaken = 5_000, dateGroup = "2024-05-21"),
        )
        fakePhotoRepository.setPhotos(photos)
        val vm = createViewModel(); advanceUntilIdle()
        vm.onScopeChanged(LibraryScope.LargeFiles)
        advanceUntilIdle()
        val large = vm.uiState.value
        val section = large.sections.single()
        assertEquals(listOf(2L, 1L), section.photos.map { it.id })
        assertEquals(SectionHeader.None, section.header)
        assertNull(section.yearHeader)
        assertNull(section.date)
        assertEquals(PhotoSortOrder.NewestFirst, large.sortOrder)
        assertEquals(PhotoSortOrder.LargestFirst, large.reviewSortOrder)
        assertFalse(large.scope.showsSortMenu)

        vm.onSortOrderChanged(PhotoSortOrder.OldestFirst)
        advanceUntilIdle()
        val stillLarge = vm.uiState.value
        assertEquals(listOf(2L, 1L), stillLarge.sections.single().photos.map { it.id })
        assertEquals(PhotoSortOrder.OldestFirst, stillLarge.sortOrder)
        assertEquals(PhotoSortOrder.LargestFirst, stillLarge.reviewSortOrder)

        vm.onScopeChanged(LibraryScope.All)
        advanceUntilIdle()
        val all = vm.uiState.value
        assertEquals(listOf(2L, 1L, 3L), all.sections.flatMap { it.photos }.map { it.id })
        assertEquals(PhotoSortOrder.OldestFirst, all.sortOrder)
        assertEquals(PhotoSortOrder.OldestFirst, all.reviewSortOrder)
        assertTrue(all.scope.showsSortMenu)
    }

    @Test
    fun `截图按月分组且超过八张不截断`() = runTest(testDispatcher) {
        val zone = java.time.ZoneId.of("UTC")
        fun shot(id: Long, date: java.time.LocalDate) = TestPhotoData.createTestPhoto(id, date.toString()).copy(
            relativePath = "Pictures/Screenshots/",
            dateTaken = date.atStartOfDay(zone).toInstant().toEpochMilli() + id,
        )
        val photos = (1L..10L).map { shot(it, java.time.LocalDate.of(2026, 10, it.toInt())) } +
            (11L..13L).map { shot(it, java.time.LocalDate.of(2025, 9, (it - 10).toInt())) } +
            TestPhotoData.createTestPhoto(14).copy(relativePath = "DCIM/Camera/", dateTaken = 9_000_000_000_000L)
        fakePhotoRepository.setPhotos(photos)
        val vm = createViewModel(); advanceUntilIdle()
        vm.onScopeChanged(LibraryScope.Screenshots)
        advanceUntilIdle()
        val sections = vm.uiState.value.sections
        assertEquals(listOf("2026-10", "2025-09"), sections.map { it.dayKey })
        assertEquals(SectionHeader.Month, sections[0].header)
        assertEquals((10L downTo 1L).toList(), sections[0].photos.map { it.id })
        assertEquals(10, sections[0].selectableIds.size)
        assertEquals(10, sections[0].totalCount)
        assertEquals(2026, sections[0].yearHeader)
        assertEquals(2025, sections[1].yearHeader)
        assertEquals(listOf(13L, 12L, 11L), sections[1].photos.map { it.id })
    }

    @Test
    fun `那年今天仍按天截断到八张_全选含全部`() = runTest(testDispatcher) {
        val zone = java.time.ZoneId.systemDefault()
        val day = previousSameDay(java.time.LocalDate.now(zone), 1)
        val photos = (1L..10L).map {
            TestPhotoData.createTestPhoto(it, day.toString()).copy(
                dateTaken = day.atStartOfDay(zone).toInstant().toEpochMilli() + it * 1000,
            )
        }
        fakePhotoRepository.setPhotos(photos)
        val vm = createViewModel(); advanceUntilIdle()
        vm.onScopeChanged(LibraryScope.OnThisDay)
        advanceUntilIdle()
        val section = vm.uiState.value.sections.single()
        assertEquals(SectionHeader.Day, section.header)
        assertEquals((10L downTo 3L).toList(), section.photos.map { it.id })
        assertEquals((10L downTo 1L).toList(), section.selectableIds)
        vm.onToggleDay(section.dayKey)
        assertEquals(10, vm.selection.value.count)
    }

    @Test
    fun `网格顺序与清理页顺序一致`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos(TestPhotoData.createMultiDateTestPhotos())
        val vm = createViewModel(); advanceUntilIdle()
        val newest = vm.uiState.value
        val shown = newest.sections.flatMap { it.photos }.map { it.id }
        val full = newest.sections.flatMap { it.selectableIds }
        assertEquals((14L downTo 1L).toList(), full)
        assertEquals(full, shown)
        assertReviewMatchesGrid(vm)

        vm.onSortOrderChanged(PhotoSortOrder.OldestFirst)
        advanceUntilIdle()
        assertEquals((1L..14L).toList(), vm.uiState.value.sections.flatMap { it.selectableIds })
        assertReviewMatchesGrid(vm)

        mockSeenDataSource.seenIds.value = setOf(14L, 10L, 1L)
        vm.onShowUnseenChanged(true)
        advanceUntilIdle()
        assertReviewMatchesGrid(vm)

        val min = SmartFilterRules.LARGE_FILE_MIN_BYTES
        fakePhotoRepository.setPhotos(
            listOf(
                TestPhotoData.createTestPhoto(1).copy(size = min + 100, dateTaken = 1_000, dateGroup = "2024-05-18"),
                TestPhotoData.createTestPhoto(2).copy(size = min + 500, dateTaken = 9_000, dateGroup = "2024-05-20"),
                TestPhotoData.createTestPhoto(3).copy(size = 100, dateTaken = 5_000, dateGroup = "2024-05-19"),
            ),
        )
        vm.onShowUnseenChanged(false)
        vm.onScopeChanged(LibraryScope.LargeFiles)
        advanceUntilIdle()
        val large = vm.uiState.value
        assertEquals(PhotoSortOrder.OldestFirst, large.sortOrder)
        assertEquals(PhotoSortOrder.LargestFirst, large.reviewSortOrder)
        assertEquals(listOf(2L, 1L), large.sections.flatMap { it.selectableIds })
        assertReviewMatchesGrid(vm)

        fakePhotoRepository.setPhotos(
            listOf(
                TestPhotoData.createTestPhoto(1, "2026-10-02").copy(relativePath = "Pictures/Screenshots/", dateTaken = 3_000),
                TestPhotoData.createTestPhoto(2, "2025-09-02").copy(relativePath = "Pictures/Screenshots/", dateTaken = 1_000),
                TestPhotoData.createTestPhoto(3, "2026-10-03").copy(relativePath = "DCIM/Camera/", dateTaken = 9_000),
            ),
        )
        vm.onSortOrderChanged(PhotoSortOrder.NewestFirst)
        vm.onScopeChanged(LibraryScope.Screenshots)
        advanceUntilIdle()
        assertEquals(listOf(1L, 2L), vm.uiState.value.sections.flatMap { it.selectableIds })
        assertReviewMatchesGrid(vm)
    }

    @Test
    fun `只预算停稳范围的左右相邻页`() = runTest(testDispatcher) {
        val min = SmartFilterRules.LARGE_FILE_MIN_BYTES
        fakePhotoRepository.setPhotos(
            listOf(
                TestPhotoData.createTestPhoto(1).copy(relativePath = "DCIM/Camera/", size = 100),
                TestPhotoData.createTestPhoto(2).copy(relativePath = "Pictures/Screenshots/", size = 100),
                TestPhotoData.createTestPhoto(3).copy(relativePath = "DCIM/Camera/", size = min),
                TestPhotoData.createTestPhoto(4).copy(relativePath = "Pictures/QQ/", size = 100),
            ),
        )
        val vm = createViewModel()
        advanceUntilIdle()

        val all = vm.uiState.value
        assertEquals(setOf(LibraryScope.All), all.pages.keys)
        assertEquals(4, all.pages.getValue(LibraryScope.All).visibleCount)
        assertEquals(LibraryContent.Similar, all.pageContent(LibraryScope.Similar))
        assertEquals(all.sections, all.pages.getValue(LibraryScope.All).sections)

        vm.onScopeChanged(LibraryScope.LargeFiles)
        advanceUntilIdle()
        val large = vm.uiState.value
        assertEquals(
            setOf(LibraryScope.LargeFiles, LibraryScope.Screenshots),
            large.pages.keys,
        )
        val largeIds = large.pages.getValue(LibraryScope.LargeFiles).sections.flatMap { it.photos }.map { it.id }.toSet()
        val shotIds = large.pages.getValue(LibraryScope.Screenshots).sections.flatMap { it.photos }.map { it.id }.toSet()
        assertEquals(setOf(3L), largeIds)
        assertEquals(setOf(2L), shotIds)
        assertEquals(large.sections.flatMap { it.photos }.map { it.id }.toSet(), largeIds)
    }

    private suspend fun assertReviewMatchesGrid(vm: AllPhotosViewModel) {
        val state = vm.uiState.value
        val gridOrder = state.sections.flatMap { it.selectableIds }
        val session = StartReviewSessionUseCase(
            fakePhotoRepository,
            SortPhotosUseCase(),
            FilterPhotosUseCase(mockSeenDataSource),
            ObservePendingFilingsUseCase(fakeAlbumRepository),
        ).invoke(
            startPhotoId = gridOrder.first(),
            sortOrder = state.reviewSortOrder,
            filterMode = state.scope.toFilterMode(),
            scope = ReviewScope.AllPhotos,
            unseenOnly = state.unseenOnly,
            unfiledOnly = state.unfiledOnly,
        )
        assertEquals(gridOrder, session.photos.map { it.id })
    }

    @Test
    fun `随机一天引导卡_满足条件预抽并异步补齐地名_关闭后持久化不再显示`() = runTest(testDispatcher) {
        val photos = listOf(
            TestPhotoData.createTestPhoto(1L, "2024-05-20").copy(dateTaken = 1_716_163_200_000L),
            TestPhotoData.createTestPhoto(2L, "2024-05-20").copy(dateTaken = 1_716_166_800_000L),
            TestPhotoData.createTestPhoto(3L, "2024-05-20").copy(dateTaken = 1_716_170_400_000L),
            TestPhotoData.createTestPhoto(4L, "2024-05-19").copy(dateTaken = 1_716_076_800_000L),
            TestPhotoData.createTestPhoto(5L, "2024-05-19").copy(dateTaken = 1_716_080_400_000L),
            TestPhotoData.createTestPhoto(6L, "2024-05-19").copy(dateTaken = 1_716_084_000_000L),
        )
        fakePhotoRepository.setPhotos(photos)

        val vm = createViewModel()
        advanceUntilIdle()

        val banner = vm.randomDayInvite.value
        assertEquals(PlaceName("杭州", "Hangzhou"), banner?.place)
        assertTrue((banner?.coverItems?.size ?: 0) == 3)

        vm.onDismissRandomDayInvite()
        advanceUntilIdle()

        assertNull(vm.randomDayInvite.value)
        assertTrue(fakeUserPreferences.observeHasSeenRandomDayInvite().first())
    }

    @Test
    fun `随机一天引导卡_不足两天或不足六张时不展示`() = runTest(testDispatcher) {
        fakePhotoRepository.setPhotos((1L..5L).map { TestPhotoData.createTestPhoto(it, "2024-05-20") })
        val vm = createViewModel()
        advanceUntilIdle()
        assertNull(vm.randomDayInvite.value)
    }

    @Test
    fun `随机一天引导卡_初始地名为空时_补授媒体定位权限后重查并补齐`() = runTest(testDispatcher) {
        val photos = listOf(
            TestPhotoData.createTestPhoto(1L, "2024-05-20").copy(dateTaken = 1_716_163_200_000L),
            TestPhotoData.createTestPhoto(2L, "2024-05-20").copy(dateTaken = 1_716_166_800_000L),
            TestPhotoData.createTestPhoto(3L, "2024-05-20").copy(dateTaken = 1_716_170_400_000L),
            TestPhotoData.createTestPhoto(4L, "2024-05-19").copy(dateTaken = 1_716_076_800_000L),
            TestPhotoData.createTestPhoto(5L, "2024-05-19").copy(dateTaken = 1_716_080_400_000L),
            TestPhotoData.createTestPhoto(6L, "2024-05-19").copy(dateTaken = 1_716_084_000_000L),
        )
        fakePhotoRepository.setPhotos(photos)
        resolvedInvitePlace = null

        val vm = createViewModel()
        advanceUntilIdle()
        assertNull(vm.randomDayInvite.value?.place)

        resolvedInvitePlace = PlaceName("杭州", "Hangzhou")
        vm.onMediaLocationPermissionGranted()
        advanceUntilIdle()

        assertEquals(PlaceName("杭州", "Hangzhou"), vm.randomDayInvite.value?.place)
    }

    @Test
    fun `多选混选统计视频条数，确认批量压缩只入队普通视频并退出多选`() = runTest(testDispatcher) {
        val img = TestPhotoData.createTestPhoto(1L, "2024-05-20").copy(mediaType = MediaType.Image)
        val vid1 = TestPhotoData.createTestPhoto(2L, "2024-05-20").copy(mediaType = MediaType.Video, size = 8_000_000L)
        val vid2 = TestPhotoData.createTestPhoto(3L, "2024-05-20").copy(mediaType = MediaType.Video, size = 12_000_000L)
        fakePhotoRepository.setPhotos(listOf(img, vid1, vid2))
        val vm = createViewModel()
        advanceUntilIdle()

        vm.onLongPressPhoto(1L)
        assertEquals(0, vm.selection.value.selectedVideoCount)
        assertTrue(vm.selection.value.hasNonVideoSelected)

        vm.onToggleSelection(2L)
        vm.onToggleSelection(3L)
        assertEquals(2, vm.selection.value.selectedVideoCount)
        assertTrue(vm.selection.value.hasNonVideoSelected)

        val pickedVideos = vm.selectedVideosForCompress()
        assertEquals(listOf(3L, 2L), pickedVideos.map { it.id })

        vm.onConfirmBatchCompress(pickedVideos, CompressVideoPlan.Preset.Compact)
        assertFalse(vm.selection.value.isSelecting)
        assertEquals(listOf(listOf(3L, 2L) to CompressVideoPlan.Preset.Compact), fakeCompressController.batches)
    }

    @Test
    fun `未归档和未看叠加_相似忽略两项_清理会话沿用筛选`() = runTest(testDispatcher) {
        val camera = TestPhotoData.createTestPhoto(1).copy(relativePath = "DCIM/Camera/")
        fakePhotoRepository.setPhotos(listOf(
            camera, camera.copy(id = 2), camera.copy(id = 3),
            camera.copy(id = 4, relativePath = "Pictures/旅行/"),
        ))
        mockSeenDataSource.markSeen(2L)
        fakeAlbumRepository.pendingFilings.value = listOf(AppPendingFilingEntry(3, "Pictures/旅行/", "旅行", 1))
        val vm = createViewModel()
        advanceUntilIdle()
        vm.onShowUnfiledChanged(true)
        advanceUntilIdle()
        assertEquals(2, vm.uiState.value.visibleCount)
        vm.onShowUnseenChanged(true)
        advanceUntilIdle()
        assertEquals(1, vm.uiState.value.visibleCount)
        assertReviewMatchesGrid(vm)
        vm.onScopeChanged(LibraryScope.Similar)
        advanceUntilIdle()
        assertEquals(4, vm.uiState.value.visibleCount)
        assertTrue(vm.uiState.value.showFilterIndicator)
    }

    @Test
    fun `批量写入等所有授权_拒绝保留队列_重试只清成功条目`() = runTest(testDispatcher) {
        val one = TestPhotoData.createTestPhoto(1).copy(relativePath = "DCIM/Camera/")
        val two = one.copy(id = 2)
        fakePhotoRepository.setPhotos(listOf(one, two))
        val first = AppPendingFilingEntry(1, "Pictures/A/", "A", 1)
        val second = AppPendingFilingEntry(2, "Pictures/B/", "B", 2)
        fakeAlbumRepository.pendingFilings.value = listOf(first, second)
        fun approval(photo: PhotoItem, remaining: List<PhotoItem> = emptyList()) =
            PhotoOperationResult.NeedSystemApproval(
                SystemMediaActionRequest(listOf(photo), SystemMediaActionType.MoveToAlbum, "token", mockk(), remaining),
            )
        fakeAlbumRepository.prepareQueue = listOf(approval(one, listOf(two)), approval(two), PhotoOperationResult.Success)
        val vm = createViewModel()
        advanceUntilIdle()
        vm.pendingFilingEffects.test {
            vm.onCommitPendingFilings()
            assertTrue(awaitItem() is PendingFilingEffect.LaunchSystemAction)
            vm.onPendingFilingApprovalResult(true)
            assertTrue(awaitItem() is PendingFilingEffect.LaunchSystemAction)
            assertTrue(fakeAlbumRepository.committed.isEmpty())
            vm.onPendingFilingApprovalResult(false)
            advanceUntilIdle()
            assertEquals(listOf(first, second), vm.uiState.value.pendingFilings)
            assertFalse(vm.uiState.value.committingPendingFilings)

            fakeAlbumRepository.failIds = setOf(2L)
            vm.onCommitPendingFilings()
            advanceUntilIdle()
            assertEquals(listOf(listOf(first, second)), fakeAlbumRepository.committed)
            assertEquals(listOf(second), vm.uiState.value.pendingFilings)
            assertTrue(vm.uiState.value.pendingFilingMessage != null)
        }
    }

    @Test
    fun `放弃待写入_清空队列_待写入的照片回到只看未归档里`() = runTest(testDispatcher) {
        val camera = TestPhotoData.createTestPhoto(1).copy(relativePath = "DCIM/Camera/")
        fakePhotoRepository.setPhotos(listOf(camera, camera.copy(id = 2)))
        fakeAlbumRepository.pendingFilings.value = listOf(AppPendingFilingEntry(2, "Pictures/A/", "A", 1))
        val vm = createViewModel()
        advanceUntilIdle()
        vm.onShowUnfiledChanged(true)
        advanceUntilIdle()
        assertEquals(1, vm.uiState.value.visibleCount)

        vm.onDiscardPendingFilings()
        advanceUntilIdle()
        assertEquals(1, fakeAlbumRepository.discardCalls)
        assertTrue(vm.uiState.value.pendingFilings.isEmpty())
        assertEquals(2, vm.uiState.value.visibleCount)
        assertTrue(fakeAlbumRepository.committed.isEmpty())
    }

    @Test
    fun `写入进行中不能放弃_队列为空时放弃不调用仓库`() = runTest(testDispatcher) {
        val one = TestPhotoData.createTestPhoto(1).copy(relativePath = "DCIM/Camera/")
        fakePhotoRepository.setPhotos(listOf(one))
        val vm = createViewModel()
        advanceUntilIdle()
        vm.onDiscardPendingFilings()
        advanceUntilIdle()
        assertEquals(0, fakeAlbumRepository.discardCalls)

        val entry = AppPendingFilingEntry(1, "Pictures/A/", "A", 1)
        fakeAlbumRepository.pendingFilings.value = listOf(entry)
        fakeAlbumRepository.prepareResult = PhotoOperationResult.NeedSystemApproval(
            SystemMediaActionRequest(listOf(one), SystemMediaActionType.MoveToAlbum, "token", mockk(), emptyList()),
        )
        advanceUntilIdle()
        vm.pendingFilingEffects.test {
            vm.onCommitPendingFilings()
            assertTrue(awaitItem() is PendingFilingEffect.LaunchSystemAction)
            assertTrue(vm.uiState.value.committingPendingFilings)
            vm.onDiscardPendingFilings()
            advanceUntilIdle()
            assertEquals(0, fakeAlbumRepository.discardCalls)
            assertEquals(listOf(entry), vm.uiState.value.pendingFilings)
            vm.onPendingFilingApprovalResult(false)
            advanceUntilIdle()
        }
    }
}

private class FakeBatchCompressController : VideoCompressController {
    override val state: StateFlow<VideoCompressQueueState> = MutableStateFlow(VideoCompressQueueState())
    val batches = mutableListOf<Pair<List<Long>, CompressVideoPlan.Preset>>()
    override suspend fun inspect(photos: List<PhotoItem>): List<VideoInspectResult> =
        photos.map { VideoInspectResult(it, null) }
    override fun enqueue(photos: List<PhotoItem>, preset: CompressVideoPlan.Preset, origin: CompressOrigin) {
        batches += photos.map { it.id } to preset
    }
    override fun openDrawer() = Unit
    override fun closeDrawer() = Unit
    override fun cancelCurrent() = Unit
    override fun removePending(photoId: Long) = Unit
    override fun stopRemaining() = Unit
    override fun dismissBanner() = Unit
    override fun dismissError() = Unit
    override fun setReviewFocusedPhoto(photoId: Long?) = Unit
    override fun markAdoptedInReview(sourceId: Long) = Unit
}

/** 往前第 n 个与今天月日相同的日期。2 月 29 日跳过非闰年。 */
private fun previousSameDay(today: java.time.LocalDate, nth: Int): java.time.LocalDate {
    var year = today.year
    var found = 0
    while (found < nth) {
        year -= 1
        if (today.monthValue == 2 && today.dayOfMonth == 29 && !java.time.Year.isLeap(year.toLong())) continue
        found++
    }
    return java.time.LocalDate.of(year, today.monthValue, today.dayOfMonth)
}
