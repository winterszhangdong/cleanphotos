package com.winters.cleanphotos.core.design

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle

/**
 * 里程表数字：每一位独立滚动，增加向上、减少向下；落定弹簧 0.75 / 400，逐位 translationY + 透明度。
 *
 * 仅按新字符测量槽位宽，退场旧字符放入不受约束的叠层中纵向滚出，避免换位数或宽窄字符切换时
 * 整行先散开再合拢。位移与透明度只在 `graphicsLayer` 阶段读取，不触发每帧重组。
 */
object Odometer {
    enum class Direction { Up, Down, None }

    fun direction(old: Long, new: Long): Direction = when {
        new > old -> Direction.Up
        new < old -> Direction.Down
        else -> Direction.None
    }
}

private class OdometerAnimationState(
    initialValue: Long,
    initialText: String,
) {
    var committedValue: Long = initialValue
    var committedText: String = initialText
    var oldText by mutableStateOf("")
    var direction by mutableStateOf(Odometer.Direction.None)
    var elapsedMs by mutableFloatStateOf(0f)
    var generation by mutableIntStateOf(0)
}

/**
 * @param value 数值，用于决定滚动方向
 * @param rolls 为 false 或系统关闭动画时直接静态切换，不滚动
 * @param format 数值到展示文本（例如千分位 "1,284"）
 */
@Composable
fun OdometerText(
    value: Long,
    style: TextStyle,
    modifier: Modifier = Modifier,
    rolls: Boolean = true,
    format: (Long) -> String = { it.toString() },
) {
    val text = format(value)
    val shouldRoll = rolls && LocalAnimationsEnabled.current
    val state = remember { OdometerAnimationState(value, text) }

    val activeTransition = text != state.committedText
    val prevValue = state.committedValue
    val prevText = state.committedText
    SideEffect {
        if (state.committedText != text) {
            if (shouldRoll) {
                state.oldText = prevText
                state.direction = Odometer.direction(prevValue, value)
                state.elapsedMs = 0f
                state.generation++
            } else {
                state.oldText = ""
                state.direction = Odometer.Direction.None
            }
        }
        state.committedValue = value
        state.committedText = text
    }

    LaunchedEffect(state.generation, shouldRoll) {
        if (!shouldRoll || state.generation == 0) {
            state.oldText = ""
            state.direction = Odometer.Direction.None
            return@LaunchedEffect
        }
        val settleMs = MotionSprings.Settle.settleMs()
        val startNanos = withFrameNanos { it }
        while (true) {
            val nowNanos = withFrameNanos { it }
            val ms = ((nowNanos - startNanos) / 1_000_000f).coerceAtMost(settleMs)
            state.elapsedMs = ms
            if (ms >= settleMs) break
        }
        state.oldText = ""
        state.direction = Odometer.Direction.None
    }

    if (!shouldRoll) {
        Row(modifier = modifier.clipToBounds().clearAndSetSemantics { contentDescription = text }) {
            Text(text = text, style = style, maxLines = 1, softWrap = false)
        }
        return
    }

    val oldSnapshot = if (activeTransition) prevText else state.oldText
    val dirSnapshot = if (activeTransition) Odometer.direction(prevValue, value) else state.direction
    val animating = oldSnapshot.isNotEmpty()

    // 逐位的 Text（滚动时新旧两位同时在场）对读屏是一串零散数字：整体读成一个数
    Row(modifier = modifier.clipToBounds().clearAndSetSemantics { contentDescription = text }) {
        text.forEachIndexed { indexFromStart, ch ->
            val keyFromEnd = text.length - indexFromStart
            val oldIndex = oldSnapshot.length - keyFromEnd
            val prevChar = if (animating && oldIndex in oldSnapshot.indices) oldSnapshot[oldIndex] else null
            val slotRolling = animating && prevChar != ch
            key(keyFromEnd) {
                Box {
                    Text(
                        text = ch.toString(),
                        style = style,
                        maxLines = 1,
                        softWrap = false,
                        modifier = Modifier.graphicsLayer {
                            if (!slotRolling) {
                                alpha = 1f
                                translationY = 0f
                                return@graphicsLayer
                            }
                            val ms = state.elapsedMs
                            val q = MotionSprings.Settle.valueAt(ms)
                            val fade = MotionEasings.Standard.transform((ms / MotionDurations.SHORT).coerceIn(0f, 1f))
                            val sign = when (dirSnapshot) {
                                Odometer.Direction.Up -> 1f
                                Odometer.Direction.Down -> -1f
                                Odometer.Direction.None -> 0f
                            }
                            alpha = fade
                            translationY = sign * size.height * (1f - q)
                        },
                    )
                    if (slotRolling && prevChar != null) {
                        Box(Modifier.matchParentSize()) {
                            Text(
                                text = prevChar.toString(),
                                style = style,
                                maxLines = 1,
                                softWrap = false,
                                modifier = Modifier
                                    .wrapContentSize(Alignment.Center, unbounded = true)
                                    .graphicsLayer {
                                        val ms = state.elapsedMs
                                        val q = MotionSprings.Settle.valueAt(ms)
                                        val fade = MotionEasings.Standard.transform((ms / MotionDurations.SHORT).coerceIn(0f, 1f))
                                        val sign = when (dirSnapshot) {
                                            Odometer.Direction.Up -> 1f
                                            Odometer.Direction.Down -> -1f
                                            Odometer.Direction.None -> 0f
                                        }
                                        alpha = 1f - fade
                                        translationY = -sign * size.height * q
                                    },
                            )
                        }
                    }
                }
            }
        }
    }
}
