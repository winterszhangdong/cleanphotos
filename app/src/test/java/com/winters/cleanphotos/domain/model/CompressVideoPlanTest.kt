package com.winters.cleanphotos.domain.model

import com.winters.cleanphotos.domain.model.CompressVideoPlan.HdrFormat
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CompressVideoPlanTest {
    @Test
    fun `4K 横竖和旋转后的 1080p 按 Clear 框缩小且不放大`() {
        assertSize(req(3840, 2160), 1920, 1080)
        assertSize(req(2160, 3840), 1080, 1920)
        assertSize(req(1920, 1080, rotation = 90), 1080, 1920)
        assertSize(req(1920, 1080, rotation = 270), 1080, 1920)
        assertSize(req(3840, 2160, rotation = 180), 1920, 1080)
        assertSize(req(1280, 720), 1280, 720)
        assertSize(req(640, 480), 640, 480)
    }

    @Test
    fun `Compact 预设按 720p 与 30fps 限制`() {
        val decision = decide(
            req(
                width = 1920,
                height = 1080,
                fps = 60f,
                fileSizeBytes = 60_000_000,
                durationMs = 10_000,
                preset = CompressVideoPlan.Preset.Compact,
            ),
        ) as CompressVideoPlan.Decision.Proceed
        assertEquals(CompressVideoPlan.Preset.Compact, decision.plan.preset)
        assertEquals(1280, decision.plan.outputWidth)
        assertEquals(720, decision.plan.outputHeight)
        assertEquals(30, decision.plan.outputFps)
    }

    @Test
    fun `框内奇数向下取偶，超出框的不因为很小就跳过`() {
        assertSize(req(1001, 800), 1000, 800)
        val over = decide(req(1921, 1080, fileSizeBytes = 100, durationMs = 10_000))
        val plan = over as CompressVideoPlan.Decision.Proceed
        assertEquals(1920, plan.plan.outputWidth)
        assertEquals(1078, plan.plan.outputHeight)
        val odd = decide(req(1920, 1081))
        val oddPlan = odd as CompressVideoPlan.Decision.Proceed
        assertEquals(1918, oddPlan.plan.outputWidth)
        assertEquals(1080, oddPlan.plan.outputHeight)
    }

    @Test
    fun `Clear 帧率封顶 60，Compact 封顶 30，未知按 30`() {
        assertEquals(60, fps(120f))
        assertEquals(30, fps(0f))
        assertEquals(30, fps(Float.NaN))
        assertEquals(24, fps(24f))
        assertEquals(30, fps(60f, CompressVideoPlan.Preset.Compact))
    }

    @Test
    fun `HEVC 与 H264 回退选择与 HDR 处理规则`() {
        val sdrHevc = decide(req(3840, 2160, supportsHevcEncode = true)) as CompressVideoPlan.Decision.Proceed
        assertEquals(CompressVideoPlan.Codec.Hevc, sdrHevc.plan.codec)
        assertEquals(HdrFormat.Sdr, sdrHevc.plan.hdrFormat)

        val h264Fallback = decide(
            req(3840, 2160, supportsHevcEncode = false),
        ) as CompressVideoPlan.Decision.Proceed
        assertEquals(CompressVideoPlan.Codec.H264, h264Fallback.plan.codec)
        assertEquals(HdrFormat.Sdr, h264Fallback.plan.hdrFormat)

        val keepHdr = decide(
            req(3840, 2160, hdrFormat = HdrFormat.Pq, supportedHdrFormats = setOf(HdrFormat.Pq)),
        ) as CompressVideoPlan.Decision.Proceed
        assertEquals(HdrFormat.Pq, keepHdr.plan.hdrFormat)

        assertEquals(
            CompressVideoPlan.Decision.HdrNotPreserved,
            decide(req(3840, 2160, hdrFormat = HdrFormat.Pq, supportedHdrFormats = setOf(HdrFormat.Hlg))),
        )
    }

    @Test
    fun `杜比视界优先保留然后回退 HLG，无法保留 HDR 时跳过`() {
        val source = req(3840, 2160, hdrFormat = HdrFormat.DolbyVision84)
        val dolby = decide(source.copy(supportedHdrFormats = setOf(HdrFormat.DolbyVision84, HdrFormat.Hlg))) as CompressVideoPlan.Decision.Proceed
        assertEquals(CompressVideoPlan.Codec.DolbyVision, dolby.plan.codec)
        assertEquals(HdrFormat.DolbyVision84, dolby.plan.hdrFormat)
        assertTrue(dolby.plan.canFallbackToHlg)
        assertEquals(1920, dolby.plan.outputWidth)
        assertEquals(1080, dolby.plan.outputHeight)

        val hlgOnly = decide(source.copy(supportedHdrFormats = setOf(HdrFormat.Hlg))) as CompressVideoPlan.Decision.Proceed
        assertEquals(CompressVideoPlan.Codec.Hevc, hlgOnly.plan.codec)
        assertEquals(HdrFormat.Hlg, hlgOnly.plan.hdrFormat)
        assertFalse(hlgOnly.plan.canFallbackToHlg)

        assertEquals(CompressVideoPlan.Decision.HdrNotPreserved, decide(source))
        assertEquals(
            CompressVideoPlan.Decision.HdrNotPreserved,
            decide(source.copy(hdrFormat = HdrFormat.Unsupported, supportedHdrFormats = setOf(HdrFormat.Hlg))),
        )
    }

    @Test
    fun `已经在目标框且预估省不出百分之十五时跳过，分辨率仍超出则不跳过`() {
        assertTrue(decide(req(1280, 720, fileSizeBytes = 700_000, durationMs = 10_000)) is CompressVideoPlan.Decision.AlreadySmall)
        assertTrue(decide(req(3840, 2160, fileSizeBytes = 700_000, durationMs = 10_000)) is CompressVideoPlan.Decision.Proceed)
    }

    @Test
    fun `省空间校验要求至少小百分之十五，时长误差超限淘汰`() {
        assertTrue(CompressVideoPlan.sizeAcceptable(1000L, 850L))
        assertFalse(CompressVideoPlan.sizeAcceptable(1000L, 851L))
        assertFalse(CompressVideoPlan.sizeAcceptable(1000L, 0L))

        assertTrue(CompressVideoPlan.durationAcceptable(10_000, 10_500))
        assertFalse(CompressVideoPlan.durationAcceptable(10_000, 10_501))
        assertTrue(CompressVideoPlan.durationAcceptable(100_000, 103_000))
        assertFalse(CompressVideoPlan.durationAcceptable(100_000, 103_001))
    }

    @Test
    fun `previewSummary 同时给出两档预估、跳过计数与 HDR 提醒标记`() {
        val requests = listOf(
            req(3840, 2160, hdrFormat = HdrFormat.Pq),
            req(3840, 2160, hdrFormat = HdrFormat.DolbyVision84, supportedHdrFormats = setOf(HdrFormat.Hlg)),
            req(1280, 720, fileSizeBytes = 600_000, durationMs = 10_000),
        )
        val summary = CompressVideoPlan.previewSummary(requests)
        assertEquals(3, summary.requestedCount)
        val clear = summary.estimates.getValue(CompressVideoPlan.Preset.Clear)
        val compact = summary.estimates.getValue(CompressVideoPlan.Preset.Compact)
        assertEquals(1, clear.runnableCount)
        assertEquals(1, clear.skippedCount)
        assertEquals(1, clear.blockedHdrCount)
        assertTrue(clear.keepsHdr)
        assertTrue(clear.convertsDolbyVisionToHlg)
        assertFalse(clear.triesDolbyVision)
        assertTrue(clear.estimatedSavedBytes > 0L)
        assertTrue(compact.totalEstimatedOutputBytes <= clear.totalEstimatedOutputBytes)
    }

    @Test
    fun `显示名按预设后缀拼接且容器是 mp4`() {
        assertEquals("clip_1080p.mp4", CompressVideoPlan.outputDisplayName("clip.mov", CompressVideoPlan.Preset.Clear))
        assertEquals("clip_720p.mp4", CompressVideoPlan.outputDisplayName("clip.mov", CompressVideoPlan.Preset.Compact))
        assertEquals("noext_1080p.mp4", CompressVideoPlan.outputDisplayName("noext"))
        assertEquals("video_720p.mp4", CompressVideoPlan.outputDisplayName(null, CompressVideoPlan.Preset.Compact))
    }

    private fun fps(playback: Float, preset: CompressVideoPlan.Preset = CompressVideoPlan.Preset.Clear): Int {
        val decision = decide(
            req(1920, 1080, fileSizeBytes = 80_000_000, durationMs = 10_000, fps = playback, preset = preset),
        )
        return (decision as CompressVideoPlan.Decision.Proceed).plan.outputFps
    }

    private fun assertSize(request: CompressVideoPlan.Request, width: Int, height: Int) {
        val plan = decide(request) as CompressVideoPlan.Decision.Proceed
        assertEquals(width, plan.plan.outputWidth)
        assertEquals(height, plan.plan.outputHeight)
    }

    private fun decide(request: CompressVideoPlan.Request) = CompressVideoPlan.decide(request)

    private fun req(
        width: Int,
        height: Int,
        rotation: Int = 0,
        fps: Float = 30f,
        fileSizeBytes: Long = 80_000_000,
        durationMs: Long = 10_000,
        hdrFormat: HdrFormat = HdrFormat.Sdr,
        preset: CompressVideoPlan.Preset = CompressVideoPlan.Preset.Clear,
        supportsHevcEncode: Boolean = true,
        supportedHdrFormats: Set<HdrFormat> = emptySet(),
    ) = CompressVideoPlan.Request(
        width = width,
        height = height,
        rotationDegrees = rotation,
        fps = fps,
        fileSizeBytes = fileSizeBytes,
        durationMs = durationMs,
        hdrFormat = hdrFormat,
        preset = preset,
        supportsHevcEncode = supportsHevcEncode,
        supportedHdrFormats = supportedHdrFormats,
    )
}
