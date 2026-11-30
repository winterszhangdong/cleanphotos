package com.winters.cleanphotos.domain.model

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * 不依赖 Android 的视频压缩规格、预设和收益判定。
 * 规格见 `docs/data-model.md`。
 */
object CompressVideoPlan {

    enum class Preset(
        val maxShortEdge: Int,
        val maxLongEdge: Int,
        val maxFps: Int,
        val hevcBaseBitrate: Long,
        val h264BaseBitrate: Long,
        val fileTag: String,
    ) {
        Clear(
            maxShortEdge = 1080,
            maxLongEdge = 1920,
            maxFps = 60,
            hevcBaseBitrate = 4_800_000L,
            h264BaseBitrate = 7_500_000L,
            fileTag = "1080p",
        ),
        Compact(
            maxShortEdge = 720,
            maxLongEdge = 1280,
            maxFps = 30,
            hevcBaseBitrate = 2_200_000L,
            h264BaseBitrate = 3_500_000L,
            fileTag = "720p",
        ),
    }

    enum class Codec {
        DolbyVision,
        Hevc,
        H264,
    }

    enum class HdrFormat {
        Sdr,
        Hlg,
        Pq,
        DolbyVision84,
        Unsupported,
    }

    const val AUDIO_BITRATE = 160_000L
    const val AUDIO_SAMPLE_RATE = 44_100
    const val HEADROOM_BYTES = 64L * 1024L * 1024L
    const val MIN_VIDEO_BITRATE = 500_000L

    private const val REFERENCE_FPS = 30.0
    private const val MIN_DURATION_TOLERANCE_MS = 500L
    private const val DURATION_TOLERANCE_RATIO = 0.03
    private const val HDR_BITRATE_MULTIPLIER = 1.15
    private const val BITRATE_CAP_TRIGGER_RATIO = 0.80
    private const val BITRATE_CAP_TARGET_RATIO = 0.65
    private const val MAX_OUTPUT_SIZE_PERCENT = 85L

    data class Request(
        val width: Int,
        val height: Int,
        val rotationDegrees: Int,
        val fps: Float,
        val fileSizeBytes: Long,
        val durationMs: Long,
        val hdrFormat: HdrFormat = HdrFormat.Sdr,
        val preset: Preset = Preset.Clear,
        val supportsHevcEncode: Boolean = true,
        val supportedHdrFormats: Set<HdrFormat> = emptySet(),
    )

    data class Plan(
        val preset: Preset,
        val codec: Codec,
        val outputWidth: Int,
        val outputHeight: Int,
        val outputFps: Int,
        val videoBitrate: Long,
        val hdrFormat: HdrFormat,
        val canFallbackToHlg: Boolean,
    )

    sealed interface Decision {
        data class Proceed(val plan: Plan) : Decision
        data object AlreadySmall : Decision
        data object HdrNotPreserved : Decision
    }

    data class PresetEstimate(
        val preset: Preset,
        val runnableCount: Int,
        val skippedCount: Int,
        val blockedHdrCount: Int,
        val totalOriginalBytes: Long,
        val totalEstimatedOutputBytes: Long,
        val knownSizeCount: Int,
        val keepsHdr: Boolean,
        val triesDolbyVision: Boolean,
        val convertsDolbyVisionToHlg: Boolean,
    ) {
        val estimatedSavedBytes: Long
            get() = max(0L, totalOriginalBytes - totalEstimatedOutputBytes)
    }

    data class PreviewSummary(
        val requestedCount: Int,
        val estimates: Map<Preset, PresetEstimate>,
    )

    fun decide(request: Request): Decision {
        if (request.width <= 0 || request.height <= 0) return Decision.AlreadySmall

        val rotatedQuarterTurns = ((request.rotationDegrees % 180) + 180) % 180 == 90
        val orientedW = if (rotatedQuarterTurns) request.height else request.width
        val orientedH = if (rotatedQuarterTurns) request.width else request.height
        val preset = request.preset

        val (boxW, boxH) = if (orientedW >= orientedH) {
            preset.maxLongEdge to preset.maxShortEdge
        } else {
            preset.maxShortEdge to preset.maxLongEdge
        }

        val (outW, outH) = fit(orientedW, orientedH, boxW, boxH)
        val sourceFps = if (request.fps > 0f && request.fps.isFinite()) request.fps.toDouble() else REFERENCE_FPS
        val outFps = min(sourceFps, preset.maxFps.toDouble()).roundToInt().coerceIn(1, preset.maxFps)

        val hdrFormat = when (request.hdrFormat) {
            HdrFormat.Sdr -> HdrFormat.Sdr
            HdrFormat.Unsupported -> return Decision.HdrNotPreserved
            in request.supportedHdrFormats -> request.hdrFormat
            HdrFormat.DolbyVision84 -> if (HdrFormat.Hlg in request.supportedHdrFormats) {
                HdrFormat.Hlg
            } else {
                return Decision.HdrNotPreserved
            }
            else -> return Decision.HdrNotPreserved
        }
        val codec = when (hdrFormat) {
            HdrFormat.DolbyVision84 -> Codec.DolbyVision
            HdrFormat.Sdr -> if (request.supportsHevcEncode) Codec.Hevc else Codec.H264
            else -> Codec.Hevc
        }

        val bitrate = computeVideoBitrate(
            preset = preset,
            codec = codec,
            hdrFormat = hdrFormat,
            outputWidth = outW,
            outputHeight = outH,
            outputFps = outFps,
            fileSizeBytes = request.fileSizeBytes,
            durationMs = request.durationMs,
        )

        val inTargetBox = orientedW <= boxW && orientedH <= boxH && sourceFps <= preset.maxFps + 0.5
        if (inTargetBox && request.fileSizeBytes > 0L && request.durationMs > 0L) {
            val estOutput = estimatedBytes(bitrate, request.durationMs)
            if (!sizeAcceptable(request.fileSizeBytes, estOutput)) {
                return Decision.AlreadySmall
            }
        }

        return Decision.Proceed(
            Plan(
                preset = preset,
                codec = codec,
                outputWidth = outW,
                outputHeight = outH,
                outputFps = outFps,
                videoBitrate = bitrate,
                hdrFormat = hdrFormat,
                canFallbackToHlg = hdrFormat == HdrFormat.DolbyVision84 && HdrFormat.Hlg in request.supportedHdrFormats,
            ),
        )
    }

    fun previewSummary(requests: List<Request>): PreviewSummary {
        val estimates = Preset.entries.associateWith { preset ->
            var runnable = 0
            var skipped = 0
            var blockedHdr = 0
            var totalOriginal = 0L
            var totalEstimated = 0L
            var knownSizeCount = 0
            var keepsHdr = false
            var triesDolbyVision = false
            var convertsDolbyVisionToHlg = false

            for (base in requests) {
                when (val decision = decide(base.copy(preset = preset))) {
                    is Decision.Proceed -> {
                        runnable++
                        val plan = decision.plan
                        if (plan.hdrFormat != HdrFormat.Sdr) keepsHdr = true
                        if (plan.hdrFormat == HdrFormat.DolbyVision84) triesDolbyVision = true
                        if (base.hdrFormat == HdrFormat.DolbyVision84 && plan.hdrFormat == HdrFormat.Hlg) {
                            convertsDolbyVisionToHlg = true
                        }
                        if (base.fileSizeBytes > 0L && base.durationMs > 0L) {
                            knownSizeCount++
                            totalOriginal += base.fileSizeBytes
                            val est = estimatedBytes(plan.videoBitrate, base.durationMs)
                            totalEstimated += est.coerceAtMost(base.fileSizeBytes)
                        }
                    }

                    Decision.AlreadySmall -> skipped++
                    Decision.HdrNotPreserved -> blockedHdr++
                }
            }

            PresetEstimate(
                preset = preset,
                runnableCount = runnable,
                skippedCount = skipped,
                blockedHdrCount = blockedHdr,
                totalOriginalBytes = totalOriginal,
                totalEstimatedOutputBytes = totalEstimated,
                knownSizeCount = knownSizeCount,
                keepsHdr = keepsHdr,
                triesDolbyVision = triesDolbyVision,
                convertsDolbyVisionToHlg = convertsDolbyVisionToHlg,
            )
        }
        return PreviewSummary(requestedCount = requests.size, estimates = estimates)
    }

    fun estimatedBytes(videoBitrate: Long, durationMs: Long): Long {
        if (durationMs <= 0L) return 0L
        val seconds = durationMs / 1000.0
        return ((videoBitrate + AUDIO_BITRATE) / 8.0 * seconds).toLong()
    }

    fun requiredFreeBytes(videoBitrate: Long, durationMs: Long): Long =
        estimatedBytes(videoBitrate, durationMs) + HEADROOM_BYTES

    fun durationAcceptable(originalMs: Long, outputMs: Long): Boolean {
        if (originalMs <= 0L || outputMs <= 0L) return false
        val tolerance = max(MIN_DURATION_TOLERANCE_MS, (originalMs * DURATION_TOLERANCE_RATIO).toLong())
        return abs(outputMs - originalMs) <= tolerance
    }

    fun sizeAcceptable(originalBytes: Long, outputBytes: Long): Boolean {
        if (outputBytes <= 0L) return false
        if (originalBytes <= 0L) return true
        return outputBytes * 100L <= originalBytes * MAX_OUTPUT_SIZE_PERCENT
    }

    fun outputDisplayName(displayName: String?, preset: Preset = Preset.Clear): String {
        val raw = displayName?.takeIf { it.isNotBlank() } ?: "video"
        val dot = raw.lastIndexOf('.')
        val stem = if (dot > 0) raw.substring(0, dot) else raw
        return "${stem}_${preset.fileTag}.mp4"
    }

    private fun fit(width: Int, height: Int, maxW: Int, maxH: Int): Pair<Int, Int> {
        val scale = min(1.0, min(maxW.toDouble() / width, maxH.toDouble() / height))
        val scaledW = evenAtLeastTwo((width * scale).toInt())
        val scaledH = evenAtLeastTwo((height * scale).toInt())
        return scaledW to scaledH
    }

    private fun evenAtLeastTwo(value: Int): Int = max(2, value and 1.inv())

    private fun computeVideoBitrate(
        preset: Preset,
        codec: Codec,
        hdrFormat: HdrFormat,
        outputWidth: Int,
        outputHeight: Int,
        outputFps: Int,
        fileSizeBytes: Long,
        durationMs: Long,
    ): Long {
        val base = when (codec) {
            Codec.DolbyVision, Codec.Hevc -> preset.hevcBaseBitrate
            Codec.H264 -> preset.h264BaseBitrate
        }
        val refPixels = preset.maxLongEdge.toDouble() * preset.maxShortEdge.toDouble()
        val pixelFactor = ((outputWidth.toLong() * outputHeight.toLong()).toDouble() / refPixels).coerceAtMost(1.0)
        val fpsFactor = sqrt(outputFps.coerceAtLeast(15) / REFERENCE_FPS)
        var bitrate = base * pixelFactor * fpsFactor
        if (hdrFormat != HdrFormat.Sdr) {
            bitrate *= HDR_BITRATE_MULTIPLIER
        }

        if (fileSizeBytes > 0L && durationMs > 0L) {
            val sourceBitrate = fileSizeBytes * 8.0 / (durationMs / 1000.0)
            if (bitrate + AUDIO_BITRATE > sourceBitrate * BITRATE_CAP_TRIGGER_RATIO) {
                bitrate = max(
                    MIN_VIDEO_BITRATE.toDouble(),
                    sourceBitrate * BITRATE_CAP_TARGET_RATIO - AUDIO_BITRATE,
                )
            }
        }
        return max(MIN_VIDEO_BITRATE, bitrate.toLong())
    }
}
