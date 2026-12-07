package com.winters.cleanphotos.feature.review

import android.net.Uri
import com.winters.cleanphotos.TestPhotoData
import com.winters.cleanphotos.domain.model.ReviewDropTarget
import com.winters.cleanphotos.domain.model.ReviewPage
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.unmockkStatic
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.Velocity
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/**
 * 自绘三页舞台的相邻页、跨天触感与离场起点。
 * 接替原 ReviewPagerLayoutTest（三页生成 / 首尾 / 越界）、SwitchReviewPhotoUseCaseTest（左右切换目标）
 * 与 ReviewBandOffsetTest（离场第一帧位置不跳）所覆盖的行为。
 */
class ReviewStageStateTest {
    private lateinit var scope: CoroutineScope

    @Before fun setUp() {
        mockkStatic(Uri::class)
        every { Uri.parse(any()) } answers { mockk(relaxed = true) }
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    }

    @After fun tearDown() {
        scope.cancel()
        unmockkStatic(Uri::class)
    }

    private fun photo(id: Long, day: String = "2024-05-20") = ReviewPage.Photo(TestPhotoData.createTestPhoto(id = id, dateGroup = day))

    private fun stage(pages: List<ReviewPage>, current: String?) = ReviewStageState(scope).apply {
        this.pages = pages
        currentKey = current
    }

    private val three = listOf(photo(1), photo(2), photo(3))

    @Test fun `第一张_只有当前页和下一页`() {
        val s = stage(three, "p1")
        assertNull(s.previousPage)
        assertEquals("p1", s.currentPage?.key)
        assertEquals("p2", s.nextPage?.key)
    }

    @Test fun `最后一张_只有上一页和当前页`() {
        val s = stage(three, "p3")
        assertEquals("p2", s.previousPage?.key)
        assertNull(s.nextPage)
    }

    @Test fun `中间张_完整三页`() {
        val s = stage(three, "p2")
        assertEquals("p1", s.previousPage?.key)
        assertEquals("p3", s.nextPage?.key)
    }

    @Test fun `快滑到的本地页在恢复序号未变时不被盖掉`() {
        val s = stage(three, null)
        s.syncFromViewModel(three, "p3", 0L)
        assertEquals("p3", s.currentKey)
        s.currentKey = "p2"
        s.syncFromViewModel(three, "p3", 0L)
        assertEquals("p2", s.currentKey)
        val kept = listOf(photo(1), photo(2))
        s.syncFromViewModel(kept, "p2", 0L)
        assertEquals("p2", s.currentKey)
    }

    @Test fun `相同旧页和key且恢复序号未变时滑走末张仍结束`() {
        val pages = listOf(photo(1))
        val s = stage(pages, null)
        s.syncFromViewModel(pages, "p1", 0L)
        assertEquals("p1", s.currentKey)
        s.sessionEndedLocally = true
        s.currentKey = null
        s.syncFromViewModel(pages, "p1", 0L)
        assertNull(s.currentKey)
        assertTrue(s.sessionEndedLocally)
    }

    @Test fun `恢复序号变化时相同页和key也回到失败的那张`() {
        val pages = listOf(photo(1))
        val s = stage(pages, null)
        s.syncFromViewModel(pages, "p1", 0L)
        s.sessionEndedLocally = true
        s.currentKey = null
        s.syncFromViewModel(pages, "p1", 1L)
        assertEquals("p1", s.currentKey)
        assertEquals("p1", s.currentPage?.key)
        assertEquals(false, s.sessionEndedLocally)
    }

    @Test fun `恢复序号变化但本地页仍有效时保留本地页`() {
        val s = stage(three, null)
        s.syncFromViewModel(three, "p2", 0L)
        assertEquals("p2", s.currentKey)
        s.currentKey = "p3"
        s.sessionEndedLocally = true
        s.syncFromViewModel(three, "p2", 1L)
        assertEquals("p3", s.currentKey)
        assertEquals(false, s.sessionEndedLocally)
    }

    @Test fun `空序列_没有任何页`() {
        val s = stage(emptyList(), null)
        assertNull(s.currentPage); assertNull(s.previousPage); assertNull(s.nextPage)
    }

    @Test fun `key 不在序列里_没有相邻页`() {
        val s = stage(three, "p99")
        assertNull(s.currentPage); assertNull(s.previousPage); assertNull(s.nextPage)
    }

    @Test fun `上下拖动垫底页_有下一页用下一页_最后一张用上一页`() {
        assertEquals("p3", stage(three, "p2").beneathPage?.key)
        assertEquals("p2", stage(three, "p3").beneathPage?.key)
        assertNull(stage(listOf(photo(1)), "p1").beneathPage)
    }

    @Test fun `跨天 CLOCK_TICK 每次跨天恰好一次_同一天不触发_初始不触发`() {
        val pages = listOf(photo(1, "d1"), photo(2, "d1"), photo(3, "d2"), photo(4, "d3"))
        val s = stage(pages, "p1")
        var ticks = 0
        s.onDayChanged = { ticks++ }
        s.noteCurrentDay(tick = true) // 进入会话第一张
        assertEquals(0, ticks)
        s.currentKey = "p2"; s.noteCurrentDay(true)
        assertEquals(0, ticks)
        s.currentKey = "p3"; s.noteCurrentDay(true)
        assertEquals(1, ticks)
        s.noteCurrentDay(true) // 同一页重复通知
        assertEquals(1, ticks)
        s.currentKey = "p4"; s.noteCurrentDay(true)
        assertEquals(2, ticks)
        s.currentKey = "p3"; s.noteCurrentDay(true) // 往回跨天
        assertEquals(3, ticks)
    }

    @Test fun `经过小结插页跨天_落到下一天照片时触发一次`() {
        val pages = listOf(photo(1, "d1"), ReviewPage.Summary("d1"), photo(2, "d2"))
        val s = stage(pages, "p1")
        var ticks = 0
        s.onDayChanged = { ticks++ }
        s.noteCurrentDay(true)
        s.currentKey = "sd1"; s.noteCurrentDay(true)
        assertEquals("小结页本身不触发", 0, ticks)
        s.currentKey = "p2"; s.noteCurrentDay(true)
        assertEquals(1, ticks)
    }

    @Test fun `撤回同步日期但不触发`() {
        val pages = listOf(photo(1, "d1"), photo(2, "d2"))
        val s = stage(pages, "p2")
        var ticks = 0
        s.onDayChanged = { ticks++ }
        s.noteCurrentDay(true)
        s.currentKey = "p1"; s.noteCurrentDay(tick = false)
        s.currentKey = "p2"; s.noteCurrentDay(true)
        assertEquals("撤回后再翻回另一天仍算一次跨天", 1, ticks)
    }

    private fun flight(kind: ExitKind, y: Float, scale: Float) = ExitFlight(
        page = photo(1), kind = kind, startY = y, startScale = scale, startSaturation = 0.5f,
        startBrightness = 0.7f, target = Offset(100f, 900f), rise = 40f,
    )

    @Test fun `离场第一帧就在松手位置_不跳`() {
        for (kind in ExitKind.entries) {
            val f = flight(kind, if (kind == ExitKind.Up) -320f else 320f, 0.9f)
            val p = ExitPath.pose(f, 0f)
            assertEquals(f.startY, p.y, 0.01f)
            assertEquals(0f, p.x, 0.01f)
            assertEquals(0.9f, p.scale, 0.001f)
            assertEquals(0.7f, p.brightness, 0.001f)
            assertEquals(1f, p.alpha, 0.001f)
        }
    }

    @Test fun `离场终点落到目标位置并缩小淡出`() {
        val up = ExitPath.pose(flight(ExitKind.Up, -200f, 0.9f), 1f)
        assertEquals(900f, up.y, 0.5f)
        assertEquals(100f, up.x, 0.5f)
        assertEquals(ExitPath.EXIT_END_SCALE, up.scale, 0.001f)
        assertEquals(0f, up.saturation, 0.001f)
        assertEquals(ExitPath.TRASH_END_BRIGHTNESS, up.brightness, 0.001f)
        assertEquals(0f, up.alpha, 0.001f)

    }

    @Test fun `下滑时舞台里只剩环境光_停在松手位置并在 MICRO 内淡掉`() {
        val f = flight(ExitKind.Down, 200f, 0.9f)
        val faded = ExitPath.pose(f, ExitPath.AMBIENT_FADE)
        assertEquals(200f, faded.y, 0.01f)
        assertEquals(0.9f, faded.scale, 0.001f)
        assertEquals(0f, faded.alpha, 0.001f)
        assertEquals(0.5f, ExitPath.pose(f, ExitPath.AMBIENT_FADE / 2f).alpha, 0.001f)
    }

    @Test fun `上滑移走加速离场且去色压暗`() {
        val f = flight(ExitKind.Up, -300f, 0.9f)
        val mid = ExitPath.pose(f, 0.5f)
        assertTrue(mid.saturation < f.startSaturation)
        assertTrue(mid.brightness < f.startBrightness)
    }

    @Test fun `撤回飞回终点在中央原尺寸_后半段才显影`() {
        val u = UndoFlight("p1", ExitKind.Up, Offset(0f, -800f), ExitPath.EXIT_END_SCALE, null)
        val end = ExitPath.undoPose(u, 1f)
        assertEquals(0f, end.x, 0.01f); assertEquals(0f, end.y, 0.01f)
        assertEquals(1f, end.scale, 0.001f); assertEquals(1f, end.brightness, 0.001f)
        assertEquals(ExitPath.TRASH_END_BRIGHTNESS, ExitPath.undoPose(u, 0.5f).brightness, 0.001f)
    }

    @Test fun `从底片袋撤回从袋口那张小相纸的大小飞回_不比离场更小`() {
        val landing = 0.07f
        val u = UndoFlight("p1", ExitKind.Down, Offset(-120f, 1000f), landing, null)
        val start = ExitPath.undoPose(u, 0f)
        assertEquals(landing, start.scale, 0.0001f)
        assertEquals(-120f, start.x, 0.01f); assertEquals(1000f, start.y, 0.01f)
        assertEquals(0f, ExitPath.undoReveal(0.5f), 0.0001f)
        assertEquals(1f, ExitPath.undoReveal(1f), 0.0001f)
    }

    private val testThresholds = ReviewThresholds(
        vertical = 300f, verticalFlingVelocity = 2000f, minFlingDistance = 60f,
        horizontal = 200f, horizontalFlingVelocity = 1500f, effectCap = 450f, edgeLength = 300f,
    )

    /** 拖动开始会启动控件淡出动画；给一个永不出帧的时钟，动画挂起到 tearDown 取消，不往外抛异常。 */
    private val stalledClock = object : androidx.compose.runtime.MonotonicFrameClock {
        override suspend fun <R> withFrameNanos(onFrame: (frameTimeNanos: Long) -> R): R = kotlinx.coroutines.awaitCancellation()
    }

    private fun bounceStage(pages: List<ReviewPage>, current: String) =
        ReviewStageState(CoroutineScope(scope.coroutineContext + stalledClock)).apply {
            this.pages = pages
            currentKey = current
            thresholds = testThresholds
            width = 1080f; height = 2400f
        }

    @Test fun `小结页上下拖_只按阻尼位移_不改 dy_不触发操作`() {
        val pages = listOf(photo(1, "d1"), ReviewPage.Summary("d1"), photo(2, "d2"))
        val s = bounceStage(pages, ReviewPage.summaryKeyOf("d1"))
        var swiped = false
        s.onSwipe = { _, _ -> swiped = true; null }
        s.handler.onDown()
        s.handler.onDragStart(DragAxis.Vertical, Offset(540f, 1200f))
        repeat(10) { s.handler.onDrag(DragAxis.Vertical, Offset(0f, 60f)) }   // 手指下移 600px
        assertEquals(0f, s.dy)
        assertTrue("应有回弹位移", s.summaryBounce > 0f)
        assertTrue("阻尼后小于手指位移且不超过阻尼长度", s.summaryBounce < 300f)
        repeat(20) { s.handler.onDrag(DragAxis.Vertical, Offset(0f, -60f)) }  // 反向上拖同样有阻尼
        assertTrue(s.summaryBounce < 0f && s.summaryBounce > -300f)
        assertTrue(!swiped)
        assertEquals(ReviewPage.summaryKeyOf("d1"), s.currentKey)
    }

    @Test fun `小结页上下拖之后_左右翻页照常可用`() {
        val pages = listOf(photo(1, "d1"), ReviewPage.Summary("d1"), photo(2, "d2"))
        val s = bounceStage(pages, ReviewPage.summaryKeyOf("d1"))
        s.handler.onDown()
        s.handler.onDragStart(DragAxis.Vertical, Offset(540f, 1200f))
        s.handler.onDrag(DragAxis.Vertical, Offset(0f, 120f))
        // 不松手结算（回弹动画需要帧时钟），直接开始下一次横向手势：位移不受上一次回弹影响
        s.handler.onDown()
        s.handler.onDragStart(DragAxis.Horizontal, Offset(540f, 1200f))
        s.handler.onDrag(DragAxis.Horizontal, Offset(-150f, 0f))
        assertEquals(-150f, s.dx)
        assertEquals("p2", s.nextPage?.key)
    }

    @Test fun `小结页点下一天_走翻页去下一页`() {
        val pages = listOf(photo(1, "d1"), ReviewPage.Summary("d1"), photo(2, "d2"))
        val s = bounceStage(pages, ReviewPage.summaryKeyOf("d1"))
        s.goNext()
        s.handler.onDown()   // 翻页动画没帧时钟，按下直接落定到目标页
        assertEquals("p2", s.currentKey)
    }

    @Test fun `横向翻页弹簧未落定时钉住视频宿主_提前切页后钉还在`() {
        val s = bounceStage(three, "p2")
        s.activeVideoHostKey = "p2"
        s.goNext()
        assertEquals("p2", s.playbackPinnedKey)
        assertEquals("p2", s.currentKey)
        s.handler.onDown()
        assertEquals("p3", s.currentKey)
        assertEquals("p2", s.playbackPinnedKey)
    }

    @Test fun `翻页目标在落定前从序列里消失_留在原页不停在空白`() {
        val s = bounceStage(three, "p2")
        s.goPrevious()   // 目标 p1，按旧序列选的
        s.pages = listOf(photo(2), photo(3))   // 新序列到了：p1 已被移走
        s.handler.onDown()
        assertEquals("p2", s.currentKey)
        assertEquals("p2", s.currentPage?.key)
    }

    @Test fun `不是视频宿主的横向翻页不钉播放器`() {
        val s = bounceStage(three, "p2")
        s.goNext()
        assertNull(s.playbackPinnedKey)
    }

    @Test fun `上下拖过阈值时落下第二根手指_放弃这次拖动_不触发操作`() {
        val s = bounceStage(three, "p2")
        var swiped = false
        s.onSwipe = { _, _ -> swiped = true; "p3" }
        s.handler.onDown()
        s.handler.onDragStart(DragAxis.Vertical, Offset(540f, 1200f))
        s.handler.onDrag(DragAxis.Vertical, Offset(0f, -400f))   // 超过 300 的阈值
        s.handler.onDragCancel()
        assertTrue(!swiped)
        assertEquals("p2", s.currentKey)
    }

    private val fourTargets = listOf(ReviewDropTarget.Favorite, ReviewDropTarget.More, ReviewDropTarget.More, ReviewDropTarget.More)

    @Test fun `下滑选袋_带自然弧线直滑锁死默认袋_照片不左右晃_刻意横拨满门槛才切格`() {
        val s = bounceStage(three, "p2")
        s.densityValue = 3f   // 1080px = 360dp
        s.dockTargets = fourTargets
        var ticks = 0
        s.onDockIndexChanged = { ticks++ }
        s.handler.onDown()
        s.handler.onDragStart(DragAxis.Vertical, Offset(540f, 1200f))
        // 向下拉 120dp（360px）同时右偏 30dp（90px，约 14°）：仍在直滑保护锥内
        s.handler.onDrag(DragAxis.Vertical, Offset(90f, 360f))
        assertEquals(0, s.dockHoverIndex)
        assertEquals(0f, s.verticalDx, 0.01f)
        assertEquals(0, ticks)
        // 停住下拉再横向推 36dp（108px）：突破锁定切到第 1 格
        s.handler.onDrag(DragAxis.Vertical, Offset(108f, 0f))
        assertEquals(1, s.dockHoverIndex)
        assertEquals(1, ticks)
        // 解锁后再右移 30px，照片才开始轻微跟手横移
        s.handler.onDrag(DragAxis.Vertical, Offset(30f, 0f))
        assertEquals(30f, s.verticalDx, 0.01f)
    }

    @Test fun `下滑选袋_靠右边起手轻微漂移不跳格_明确横推解锁后再切后续格`() {
        val s = bounceStage(three, "p2")
        s.densityValue = 3f   // 1080px = 360dp
        s.dockTargets = fourTargets
        s.handler.onDown()
        // 靠右起手（x = 300dp），先往下拉 67dp，同时轻微向右偏 12dp：绝不误切
        s.handler.onDragStart(DragAxis.Vertical, Offset(900f, 1200f))
        s.handler.onDrag(DragAxis.Vertical, Offset(36f, 200f))
        assertEquals(0, s.dockHoverIndex)
        // 再明确向右推 36dp（108px）解锁切到第 1 格
        s.handler.onDrag(DragAxis.Vertical, Offset(108f, 0f))
        assertEquals(1, s.dockHoverIndex)
        // 反向往左拉回起点
        s.handler.onDrag(DragAxis.Vertical, Offset(-120f, 0f))
        assertEquals(0, s.dockHoverIndex)
    }

    @Test fun `下滑选袋_微下拉解锁选相册后松手直接提交_无需再拉满阈值`() {
        val albumA = ReviewDropTarget.Album(com.winters.cleanphotos.domain.model.PhotoAlbum("Pictures/A/", "A", 1, emptyList()))
        val albumB = ReviewDropTarget.Album(com.winters.cleanphotos.domain.model.PhotoAlbum("Pictures/B/", "B", 1, emptyList()))
        val s = bounceStage(three, "p2")
        s.densityValue = 3f   // thresholds.vertical = 300px = 100dp
        s.dockTargets = listOf(ReviewDropTarget.Favorite, albumA, albumB, ReviewDropTarget.More)
        s.defaultDropTarget = albumA
        var dropped: ReviewDropTarget? = null
        s.onDropTarget = { _, target -> dropped = target; "p3" }

        s.handler.onDown()
        s.handler.onDragStart(DragAxis.Vertical, Offset(540f, 1200f))
        // 仅下拉 40dp（120px，远未到 300px 阈值），然后横拨 36dp（108px）选中 albumB
        s.handler.onDrag(DragAxis.Vertical, Offset(0f, 120f))
        assertEquals(false, s.pastThreshold)
        s.handler.onDrag(DragAxis.Vertical, Offset(108f, 0f))
        assertEquals(2, s.dockHoverIndex)
        assertTrue(s.dockUnlocked)
        assertTrue(s.pastThreshold)
        // 直接松手（无甩动速度）：立刻收进 albumB
        s.handler.onDragEnd(DragAxis.Vertical, Velocity.Zero)
        assertEquals(albumB, dropped)
        assertEquals("p3", s.currentKey)
        assertEquals(false, s.dockUnlocked)
    }

    @Test fun `下滑选袋_微下拉解锁后推回起手位置松手取消_不提交`() {
        val albumA = ReviewDropTarget.Album(com.winters.cleanphotos.domain.model.PhotoAlbum("Pictures/A/", "A", 1, emptyList()))
        val albumB = ReviewDropTarget.Album(com.winters.cleanphotos.domain.model.PhotoAlbum("Pictures/B/", "B", 1, emptyList()))
        val s = bounceStage(three, "p2")
        s.densityValue = 3f
        s.dockTargets = listOf(ReviewDropTarget.Favorite, albumA, albumB, ReviewDropTarget.More)
        s.defaultDropTarget = albumA
        var dropped: ReviewDropTarget? = null
        s.onDropTarget = { _, target -> dropped = target; "p3" }

        s.handler.onDown()
        s.handler.onDragStart(DragAxis.Vertical, Offset(540f, 1200f))
        s.handler.onDrag(DragAxis.Vertical, Offset(0f, 120f))
        s.handler.onDrag(DragAxis.Vertical, Offset(108f, 0f))
        assertTrue(s.dockUnlocked)
        assertTrue(s.isDockVisible)
        // 反悔：往上推回到 dy = 6dp（18px ≤ 8dp 取消线）
        s.handler.onDrag(DragAxis.Vertical, Offset(0f, -102f))
        assertEquals(false, s.dockUnlocked)
        assertEquals(false, s.pastThreshold)
        assertEquals(false, s.isDockVisible)
        s.handler.onDragEnd(DragAxis.Vertical, Velocity.Zero)
        assertNull(dropped)
        assertEquals("p2", s.currentKey)
    }

    @Test fun `连续下滑跨天_小结还不在舞台列表时补上_旧序列也不盖掉`() {
        val day = "d1"
        val pages = listOf(photo(1, day), photo(2, day))
        val s = bounceStage(pages, "p1")
        val summaryKey = ReviewPage.summaryKeyOf(day)
        s.onSwipe = { _, _ -> summaryKey }
        s.handler.onDown()
        s.handler.onDragStart(DragAxis.Vertical, Offset(540f, 1200f))
        s.handler.onDrag(DragAxis.Vertical, Offset(0f, 400f)) // 超过 300 的阈值
        s.handler.onDragEnd(DragAxis.Vertical, Velocity.Zero)
        assertEquals(summaryKey, s.currentKey)
        assertNotNull(s.currentPage)
        s.syncFromViewModel(listOf(photo(2, day)), "p2", 0L)
        assertEquals(summaryKey, s.currentKey)
        assertNotNull(s.currentPage)
    }

    @Test fun `左右或上下拖动开始就收回详情_平移不收`() {
        val s = bounceStage(three, "p2")
        var n = 0
        s.onDetailsDismiss = { n++ }
        s.handler.onDragStart(DragAxis.Horizontal, Offset(540f, 1200f))
        s.handler.onDragStart(DragAxis.Vertical, Offset(540f, 1200f))
        s.handler.onDragStart(DragAxis.Pan, Offset(540f, 1200f))
        assertEquals(2, n)
    }

    @Test fun `翻页和读屏上下滑也收回详情`() {
        val s = bounceStage(three, "p2")
        var n = 0
        s.onDetailsDismiss = { n++ }
        s.goPrevious()
        assertEquals(1, n)
        s.handler.onDown()
        s.onSwipe = { _, _ -> "p3" }
        assertTrue(s.accessibilitySwipe(up = true))
        assertEquals(2, n)
    }

    @Test fun `放大后拖动_横图上下不能拖出照片_左右拖到照片边缘为止`() {
        val wide = ReviewPage.Photo(TestPhotoData.createTestPhoto(id = 1).copy(width = 4000, height = 3000))
        val s = bounceStage(listOf(wide), "p1")
        s.handler.onPinch(Offset(540f, 1200f), 2f, Offset.Zero)
        val z = s.zoom
        assertTrue("放大后仍应小于 2400 / 810", z > 1f && 810f * z < 2400f)
        s.handler.onDrag(DragAxis.Pan, Offset(5000f, 5000f))
        // 显示 1080×810：放大后高没超出 2400，上下不能拖；宽超出 1080，拖到照片边缘为止
        assertEquals(1080f * (z - 1f) / 2f, s.zoomOffset.x, 0.01f)
        assertEquals(0f, s.zoomOffset.y, 0.01f)
    }

    @Test fun `禁用上下滑后拦截竖拖和读屏上下滑但仍允许左右翻页`() {
        val s = bounceStage(three, "p2")
        s.verticalEnabled = { false }
        var swiped = false
        s.onSwipe = { _, _ -> swiped = true; "p3" }

        s.handler.onDown()
        s.handler.onDragStart(DragAxis.Vertical, Offset(540f, 1200f))
        s.handler.onDrag(DragAxis.Vertical, Offset(0f, 400f))
        s.handler.onDragEnd(DragAxis.Vertical, Velocity.Zero)
        assertEquals(0f, s.dy, 0.01f)
        assertEquals("p2", s.currentKey)
        assertTrue(!swiped)
        assertTrue(!s.accessibilitySwipe(up = true))

        s.goNext()
        s.handler.onDown()
        assertEquals("p3", s.currentKey)
    }
}
