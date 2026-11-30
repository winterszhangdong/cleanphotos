package com.winters.cleanphotos.core.media

import android.content.Context
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.container.Mp4LocationData
import androidx.media3.container.Mp4TimestampData
import androidx.media3.container.NalUnitUtil
import androidx.media3.effect.Presentation
import androidx.media3.transformer.AudioEncoderSettings
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.InAppMp4Muxer
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import com.winters.cleanphotos.domain.model.CompressFailure
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.domain.model.CompressVideoPlan.HdrFormat
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import java.nio.ByteBuffer
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

sealed interface CompressEncodeResult {
    data class Ready(val file: File, val durationMs: Long, val outputBytes: Long) : CompressEncodeResult
    data class Stopped(val failure: CompressFailure) : CompressEncodeResult
}

/**
 * Media3 Transformer 1.11 + InAppMp4Muxer（把拍摄时间与地理坐标写入 MP4 文件头）。
 * HDR 成品必须保留动态范围。杜比视界 8.4 可回退到兼容的 HLG 层，SDR 可回退 H.264。
 */
@OptIn(UnstableApi::class)
@Singleton
class Media3VideoCompressor @Inject constructor(
    @ApplicationContext private val context: Context,
) {
    suspend fun compress(
        uri: Uri,
        plan: CompressVideoPlan.Plan,
        samsungSefSlowMotion: Boolean,
        dateTakenMs: Long?,
        latitude: Double?,
        longitude: Double?,
        onProgress: (Int) -> Unit,
    ): CompressEncodeResult {
        val dir = File(context.cacheDir, "compress").apply { mkdirs() }
        val output = File(dir, "${System.nanoTime()}.mp4")
        return try {
            withContext(Dispatchers.Main) {
                runAttempts(
                    uri = uri,
                    plan = plan,
                    samsungSefSlowMotion = samsungSefSlowMotion,
                    dateTakenMs = dateTakenMs,
                    latitude = latitude,
                    longitude = longitude,
                    output = output,
                    onProgress = onProgress,
                )
            }
        } catch (e: CancellationException) {
            withContext(NonCancellable) { output.delete() }
            throw e
        }
    }

    private suspend fun runAttempts(
        uri: Uri,
        plan: CompressVideoPlan.Plan,
        samsungSefSlowMotion: Boolean,
        dateTakenMs: Long?,
        latitude: Double?,
        longitude: Double?,
        output: File,
        onProgress: (Int) -> Unit,
    ): CompressEncodeResult {
        var attempt = Attempt(
            codec = plan.codec,
            aac = false,
            fixedFps = false,
            sef = samsungSefSlowMotion,
        )
        val tried = HashSet<Attempt>()
        while (tried.add(attempt)) {
            output.delete()
            try {
                export(
                    uri = uri,
                    plan = plan,
                    attempt = attempt,
                    dateTakenMs = dateTakenMs,
                    latitude = latitude,
                    longitude = longitude,
                    output = output,
                    onProgress = onProgress,
                )
                val expectedHdr = if (plan.hdrFormat == HdrFormat.DolbyVision84 &&
                    attempt.codec == CompressVideoPlan.Codec.Hevc
                ) HdrFormat.Hlg else plan.hdrFormat
                if (expectedHdr != HdrFormat.Sdr) {
                    val actualHdr = withContext(Dispatchers.IO) { readOutputHdr(output) }
                    // Transformer can complete successfully after an implicit SDR fallback.
                    val valid = actualHdr == expectedHdr || (attempt.codec == CompressVideoPlan.Codec.DolbyVision &&
                        plan.canFallbackToHlg && actualHdr == HdrFormat.Hlg)
                    if (!valid) {
                        output.delete()
                        val next = hlgFallback(attempt, plan)
                            ?: return CompressEncodeResult.Stopped(CompressFailure.HdrNotPreserved)
                        attempt = next
                        continue
                    }
                }
                val duration = withContext(Dispatchers.IO) { readDuration(output) }
                val bytes = output.length()
                if (duration == null || bytes <= 0L) {
                    output.delete()
                    return CompressEncodeResult.Stopped(CompressFailure.Failed)
                }
                return CompressEncodeResult.Ready(output, duration, bytes)
            } catch (e: CancellationException) {
                output.delete()
                throw e
            } catch (e: Exception) {
                output.delete()
                val next = nextAttempt(attempt, e, plan)
                    ?: return CompressEncodeResult.Stopped(terminal(e, plan.hdrFormat))
                attempt = next
            }
        }
        output.delete()
        return CompressEncodeResult.Stopped(CompressFailure.Failed)
    }

    private suspend fun export(
        uri: Uri,
        plan: CompressVideoPlan.Plan,
        attempt: Attempt,
        dateTakenMs: Long?,
        latitude: Double?,
        longitude: Double?,
        output: File,
        onProgress: (Int) -> Unit,
    ) {
        val presentation = Presentation.createForWidthAndHeight(
            plan.outputWidth,
            plan.outputHeight,
            Presentation.LAYOUT_SCALE_TO_FIT,
        )
        val edited = EditedMediaItem.Builder(MediaItem.fromUri(uri))
            .setEffects(Effects(emptyList<androidx.media3.common.audio.AudioProcessor>(), listOf<Effect>(presentation)))
            .setFlattenForSlowMotion(attempt.sef)
            .apply {
                if (attempt.fixedFps) {
                    setFrameRate(plan.outputFps.coerceIn(1, plan.preset.maxFps))
                }
            }
            .build()
        val composition = Composition.Builder(EditedMediaItemSequence.Builder(listOf(edited)).build())
            .setHdrMode(Composition.HDR_MODE_KEEP_HDR)
            .build()
        val targetBitrate = if (attempt.codec != CompressVideoPlan.Codec.H264 || attempt.codec == plan.codec) {
            plan.videoBitrate
        } else {
            val scale = plan.preset.h264BaseBitrate.toDouble() / plan.preset.hevcBaseBitrate.toDouble()
            (plan.videoBitrate * scale).toLong().coerceAtLeast(CompressVideoPlan.MIN_VIDEO_BITRATE)
        }
        val encoder = DefaultEncoderFactory.Builder(context)
            .setRequestedVideoEncoderSettings(
                VideoEncoderSettings.Builder().setBitrate(targetBitrate.coerceAtMost(Int.MAX_VALUE.toLong()).toInt()).build(),
            )
            .apply {
                if (attempt.aac) {
                    setRequestedAudioEncoderSettings(
                        AudioEncoderSettings.Builder()
                            .setBitrate(CompressVideoPlan.AUDIO_BITRATE.toInt())
                            .setProfile(MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                            .build(),
                    )
                }
            }
            .build()
        val metadataProvider = InAppMp4Muxer.MetadataProvider { entries ->
            if (dateTakenMs != null && dateTakenMs > 0L) {
                entries.removeIf { it is Mp4TimestampData }
                val mp4Seconds = Mp4TimestampData.unixTimeToMp4TimeSeconds(dateTakenMs)
                entries.add(Mp4TimestampData(mp4Seconds, mp4Seconds))
            }
            if (latitude != null && longitude != null) {
                entries.removeIf { it is Mp4LocationData }
                entries.add(Mp4LocationData(latitude.toFloat(), longitude.toFloat()))
            }
        }
        val videoMime = when (attempt.codec) {
            CompressVideoPlan.Codec.DolbyVision -> MimeTypes.VIDEO_DOLBY_VISION
            CompressVideoPlan.Codec.Hevc -> MimeTypes.VIDEO_H265
            CompressVideoPlan.Codec.H264 -> MimeTypes.VIDEO_H264
        }
        val transformer = Transformer.Builder(context)
            .setVideoMimeType(videoMime)
            .apply { if (attempt.aac) setAudioMimeType(MimeTypes.AUDIO_AAC) }
            .setEncoderFactory(encoder)
            .setMuxerFactory(InAppMp4Muxer.Factory(metadataProvider))
            .build()
        coroutineScope {
            val progress = launch {
                val holder = ProgressHolder()
                var last = -1
                while (isActive) {
                    if (transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE && holder.progress != last) {
                        last = holder.progress
                        onProgress(holder.progress.coerceIn(0, 100))
                    }
                    delay(200)
                }
            }
            try {
                suspendCancellableCoroutine { cont ->
                    val listener = object : Transformer.Listener {
                        override fun onCompleted(composition: Composition, exportResult: androidx.media3.transformer.ExportResult) {
                            transformer.removeListener(this)
                            if (cont.isActive) cont.resume(Unit)
                        }

                        override fun onError(
                            composition: Composition,
                            exportResult: androidx.media3.transformer.ExportResult,
                            exportException: ExportException,
                        ) {
                            transformer.removeListener(this)
                            if (cont.isActive) cont.resumeWithException(exportException)
                        }
                    }
                    transformer.addListener(listener)
                    cont.invokeOnCancellation { transformer.cancel() }
                    try {
                        transformer.start(composition, output.absolutePath)
                    } catch (e: Exception) {
                        transformer.removeListener(listener)
                        if (cont.isActive) cont.resumeWithException(e)
                    }
                }
            } finally {
                progress.cancel()
            }
        }
    }

    private fun nextAttempt(
        current: Attempt,
        error: Throwable,
        plan: CompressVideoPlan.Plan,
    ): Attempt? {
        val code = findExport(error)?.errorCode ?: 0
        val text = blob(error)
        if (isSpaceOrDecoderError(code, text)) return null
        if (current.codec == CompressVideoPlan.Codec.Hevc && plan.hdrFormat == HdrFormat.Sdr &&
            isVideoEncodeError(code, text)
        ) {
            return current.copy(codec = CompressVideoPlan.Codec.H264)
        }
        if (!current.aac && isAudioMux(code, text)) return current.copy(aac = true)
        if (!current.fixedFps && isTimestamp(text)) return current.copy(fixedFps = true)
        return hlgFallback(current, plan)
    }

    private fun hlgFallback(attempt: Attempt, plan: CompressVideoPlan.Plan): Attempt? =
        attempt.copy(codec = CompressVideoPlan.Codec.Hevc)
            .takeIf { attempt.codec == CompressVideoPlan.Codec.DolbyVision && plan.canFallbackToHlg }

    private fun isSpaceOrDecoderError(code: Int, text: String): Boolean {
        if (text.contains("ENOSPC") || text.contains("No space left", ignoreCase = true)) return true
        return code == ExportException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED ||
            code == ExportException.ERROR_CODE_DECODER_INIT_FAILED ||
            code == ExportException.ERROR_CODE_DECODING_FAILED
    }

    private fun isVideoEncodeError(code: Int, text: String): Boolean {
        if (code == ExportException.ERROR_CODE_ENCODER_INIT_FAILED ||
            code == ExportException.ERROR_CODE_ENCODING_FAILED ||
            code == ExportException.ERROR_CODE_ENCODING_FORMAT_UNSUPPORTED ||
            code == ExportException.ERROR_CODE_VIDEO_FRAME_PROCESSING_FAILED
        ) {
            return true
        }
        return text.contains("hevc", ignoreCase = true) ||
            text.contains("h265", ignoreCase = true) ||
            text.contains("encoder", ignoreCase = true)
    }

    private fun isAudioMux(code: Int, text: String): Boolean {
        if (code == ExportException.ERROR_CODE_MUXING_FAILED ||
            code == ExportException.ERROR_CODE_AUDIO_PROCESSING_FAILED
        ) {
            return true
        }
        return text.contains("audio", ignoreCase = true) &&
            (text.contains("mux", ignoreCase = true) || text.contains("mime", ignoreCase = true) ||
                text.contains("unsupported", ignoreCase = true))
    }

    private fun isTimestamp(text: String): Boolean =
        text.contains("timestamp", ignoreCase = true) ||
            text.contains("timeUs") ||
            text.contains("monotonic", ignoreCase = true) ||
            text.contains("presentationTime")

    private fun terminal(error: Throwable, hdrFormat: HdrFormat): CompressFailure {
        val code = findExport(error)?.errorCode ?: 0
        val text = blob(error)
        if (text.contains("ENOSPC") || text.contains("No space left", ignoreCase = true)) {
            return CompressFailure.NotEnoughSpace
        }
        if (code == ExportException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED ||
            code == ExportException.ERROR_CODE_DECODER_INIT_FAILED ||
            code == ExportException.ERROR_CODE_DECODING_FAILED
        ) {
            return CompressFailure.Undecodable
        }
        return if (hdrFormat == HdrFormat.Sdr) CompressFailure.Failed else CompressFailure.HdrNotPreserved
    }

    private fun findExport(error: Throwable): ExportException? {
        var current: Throwable? = error
        var guard = 0
        while (current != null && guard < 8) {
            if (current is ExportException) return current
            current = current.cause
            guard++
        }
        return null
    }

    private fun blob(error: Throwable): String = buildString {
        var current: Throwable? = error
        var guard = 0
        while (current != null && guard < 8) {
            append(current.javaClass.name).append(' ').append(current.message).append('\n')
            current = current.cause
            guard++
        }
    }

    private fun readDuration(file: File): Long? {
        if (!file.exists() || file.length() <= 0L) return null
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.absolutePath)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
        } finally {
            retriever.release()
        }
    }

    private fun readOutputHdr(file: File): HdrFormat {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(file.absolutePath)
            for (index in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(index)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (!mime.startsWith("video/")) continue
                if (format.integerOrNull(MediaFormat.KEY_COLOR_STANDARD) != MediaFormat.COLOR_STANDARD_BT2020) {
                    return HdrFormat.Unsupported
                }
                val hdr = format.videoHdrFormat(mime)
                return when (mime) {
                    MimeTypes.VIDEO_DOLBY_VISION ->
                        if (hdr == HdrFormat.DolbyVision84 && hasDolbyMetadata(extractor, index)) hdr else HdrFormat.Unsupported
                    MimeTypes.VIDEO_H265 ->
                        if (format.integerOrNull(MediaFormat.KEY_PROFILE) in HEVC_10_BIT_PROFILES) hdr else HdrFormat.Unsupported
                    else -> HdrFormat.Unsupported
                }
            }
            return HdrFormat.Unsupported
        } finally {
            extractor.release()
        }
    }

    private fun hasDolbyMetadata(extractor: MediaExtractor, track: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        extractor.selectTrack(track)
        val sampleSize = extractor.sampleSize
        if (sampleSize !in 1..Int.MAX_VALUE.toLong()) return false
        val sample = ByteBuffer.allocate(sampleSize.toInt())
        val size = extractor.readSampleData(sample, 0)
        if (size < 5) return false
        val bytes = sample.array()
        val prefixFlags = BooleanArray(3)
        var start = NalUnitUtil.findNalUnit(bytes, 0, size, prefixFlags)
        while (start + 3 < size) {
            // The muxer can write a Dolby Vision header from the profile alone. Verify the sample carries RPU metadata.
            if (NalUnitUtil.getH265NalUnitType(bytes, start) == DOLBY_RPU_NAL_TYPE) return true
            start = NalUnitUtil.findNalUnit(bytes, start + 4, size, prefixFlags)
        }
        return false
    }

    private data class Attempt(
        val codec: CompressVideoPlan.Codec,
        val aac: Boolean,
        val fixedFps: Boolean,
        val sef: Boolean,
    )

    private companion object {
        const val DOLBY_RPU_NAL_TYPE = 62
        val HEVC_10_BIT_PROFILES = setOf(
            MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10,
            MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10HDR10,
            MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10HDR10Plus,
        )
    }
}
