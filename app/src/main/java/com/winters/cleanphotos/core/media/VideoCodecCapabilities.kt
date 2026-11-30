package com.winters.cleanphotos.core.media

import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.ColorInfo
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.EncoderUtil
import com.winters.cleanphotos.domain.model.CompressVideoPlan.HdrFormat
import javax.inject.Inject
import javax.inject.Singleton

/**
 * 探测本机硬件视频编码能力，HDR 按 Media3 的实际编码要求逐种匹配。
 */
@OptIn(UnstableApi::class)
@Singleton
class VideoCodecCapabilities @Inject constructor() {
    data class Capabilities(
        val supportsHevcEncode: Boolean,
        val supportedHdrFormats: Set<HdrFormat>,
    )

    private val cached: Capabilities by lazy { probe() }

    fun detect(): Capabilities = cached

    private fun probe(): Capabilities {
        val infos = runCatching { MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos }.getOrNull()
            ?: return Capabilities(supportsHevcEncode = false, supportedHdrFormats = emptySet())

        val supportsHevc = infos.any { info ->
            info.isEncoder && isHardware(info) &&
                info.supportedTypes.any { it.equals(MediaFormat.MIMETYPE_VIDEO_HEVC, ignoreCase = true) }
        }
        val hdrFormats = buildSet {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                if (supportsHdr(MimeTypes.VIDEO_H265, C.COLOR_TRANSFER_HLG)) add(HdrFormat.Hlg)
                if (supportsHdr(MimeTypes.VIDEO_H265, C.COLOR_TRANSFER_ST2084)) add(HdrFormat.Pq)
                if (supportsHdr(MimeTypes.VIDEO_DOLBY_VISION, C.COLOR_TRANSFER_HLG)) add(HdrFormat.DolbyVision84)
            }
        }
        return Capabilities(supportsHevc, hdrFormats)
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private fun supportsHdr(mime: String, transfer: Int): Boolean {
        val colorInfo = ColorInfo.Builder()
            .setColorSpace(C.COLOR_SPACE_BT2020)
            .setColorTransfer(transfer)
            .setColorRange(C.COLOR_RANGE_LIMITED)
            .build()
        return EncoderUtil.getSupportedEncodersForHdrEditing(mime, colorInfo).any { info ->
            isHardware(info) && MediaCodecInfo.CodecCapabilities.COLOR_Format32bitABGR2101010 in
                EncoderUtil.getSupportedColorFormats(info, mime)
        }
    }

    private fun isHardware(info: MediaCodecInfo): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            return info.isHardwareAccelerated
        }
        val name = info.name
        return !name.startsWith("OMX.google.", ignoreCase = true) &&
            !name.startsWith("c2.android.", ignoreCase = true) &&
            !name.contains(".sw.", ignoreCase = true)
    }

}

internal fun MediaFormat.videoHdrFormat(mime: String): HdrFormat {
    val transfer = integerOrNull(MediaFormat.KEY_COLOR_TRANSFER)
    if (mime == MimeTypes.VIDEO_DOLBY_VISION) {
        // Profile 8 also has a PQ variant. The HLG transfer identifies the 8.4 base layer.
        val profile = integerOrNull(MediaFormat.KEY_PROFILE)
        return if (profile == MediaCodecInfo.CodecProfileLevel.DolbyVisionProfileDvheSt &&
            transfer == MediaFormat.COLOR_TRANSFER_HLG
        ) HdrFormat.DolbyVision84 else HdrFormat.Unsupported
    }
    return when (transfer) {
        MediaFormat.COLOR_TRANSFER_HLG -> HdrFormat.Hlg
        MediaFormat.COLOR_TRANSFER_ST2084 -> HdrFormat.Pq
        else -> HdrFormat.Sdr
    }
}

internal fun MediaFormat.integerOrNull(key: String): Int? =
    if (containsKey(key)) getInteger(key) else null
