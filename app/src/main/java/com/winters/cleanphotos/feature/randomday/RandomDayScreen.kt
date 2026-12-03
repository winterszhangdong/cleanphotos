package com.winters.cleanphotos.feature.randomday

import android.app.Activity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomIcons
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.EmptyStateArea
import com.winters.cleanphotos.core.design.EmptyTitleAndBody
import com.winters.cleanphotos.core.design.GlassBackdropHost
import com.winters.cleanphotos.core.design.GlassIconButton
import com.winters.cleanphotos.core.design.PaperButton
import com.winters.cleanphotos.core.design.SystemBarIcons
import com.winters.cleanphotos.core.design.glassBackdropSource
import com.winters.cleanphotos.core.navigation.AppDockEffect
import com.winters.cleanphotos.core.navigation.BackdropSnapshot
import com.winters.cleanphotos.core.navigation.DockMode
import com.winters.cleanphotos.core.navigation.LocalNavAnimatedScope
import com.winters.cleanphotos.core.navigation.LocalSharedTransitionScope
import com.winters.cleanphotos.core.navigation.predictiveBackdrop
import com.winters.cleanphotos.core.navigation.predictiveClip
import com.winters.cleanphotos.core.navigation.predictiveShrink
import com.winters.cleanphotos.core.navigation.rememberPredictiveBack
import com.winters.cleanphotos.core.permission.PermissionChecker
import com.winters.cleanphotos.domain.model.PlaceName
import com.winters.cleanphotos.domain.model.ReviewEffect
import com.winters.cleanphotos.feature.review.ReviewScreen
import com.winters.cleanphotos.feature.review.ReviewViewModel

/**
 * 「随机一天（暗房抽片）」单宿主路由：内部在封皮 [RandomDayCover] 与单日清理 [ReviewScreen] 间切换，
 * 避免「换一天 / 再抽一天」反复叠加清理栈帧。
 */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun RandomDayRoute(
    seedDayKey: String?,
    seedPlace: PlaceName?,
    onNavigateBack: () -> Unit,
    viewModel: RandomDayViewModel = hiltViewModel(),
    reviewViewModel: ReviewViewModel = hiltViewModel(),
) {
    val phase by viewModel.phase.collectAsStateWithLifecycle()
    val reviewUiState by reviewViewModel.uiState.collectAsStateWithLifecycle()
    val context = LocalContext.current

    LifecycleResumeEffect(viewModel) {
        viewModel.onMediaLocationAvailabilityChanged(PermissionChecker.hasMediaLocationPermission(context))
        onPauseOrDispose { }
    }

    val systemMediaLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.StartIntentSenderForResult(),
    ) { result ->
        reviewViewModel.onSystemMediaActionResult(result.resultCode == Activity.RESULT_OK)
    }
    LaunchedEffect(reviewViewModel) {
        reviewViewModel.effects.collect { effect ->
            when (effect) {
                is ReviewEffect.LaunchSystemMediaAction ->
                    systemMediaLauncher.launch(IntentSenderRequest.Builder(effect.request.intentSender).build())
            }
        }
    }

    LaunchedEffect(seedDayKey, seedPlace) {
        viewModel.start(seedDayKey = seedDayKey, seedPlace = seedPlace)
    }

    when (val current = phase) {
        RandomDayPhase.Loading -> {
            GlassBackdropHost {
                AppDockEffect(DockMode.Hidden)
                SystemBarIcons(lightBackground = false)
                Box(Modifier.fillMaxSize().background(DarkroomColors.Room))
            }
        }

        is RandomDayPhase.Cover -> {
            RandomDayCover(
                phase = current,
                onBackClick = onNavigateBack,
                onForward = viewModel::onForward,
                onBack = viewModel::onBack,
                onOpenDay = viewModel::onOpenDay,
            )
        }

        is RandomDayPhase.Review -> {
            key(current.sessionId) {
                LaunchedEffect(current.sessionId) {
                    reviewViewModel.initializeRandomDay(current.sessionId, current.photos, current.context)
                }
                CompositionLocalProvider(
                    LocalSharedTransitionScope provides null,
                    LocalNavAnimatedScope provides null,
                ) {
                    if (reviewUiState.randomDay == current.context) {
                        ReviewScreen(
                            uiState = reviewUiState,
                            onSwipeUp = reviewViewModel::onSwipeUp,
                            onSwipeDown = reviewViewModel::onSwipeDown,
                            onDropPhoto = reviewViewModel::dropPhoto,
                            onSelectDefaultTarget = reviewViewModel::selectDefaultTarget,
                            onCreateAlbum = reviewViewModel::createAlbum,
                            onPageSettled = reviewViewModel::onPageSettled,
                            onUndo = reviewViewModel::onUndo,
                            onUndoExpired = reviewViewModel::onUndoExpired,
                            onDismissError = reviewViewModel::dismissError,
                            onNavigateBack = onNavigateBack,
                            onDismissTutorial = reviewViewModel::dismissTutorial,
                            onPlaybackMuted = reviewViewModel::onPlaybackMuted,
                            onInspectCompress = reviewViewModel::inspectCompress,
                            onConfirmCompress = reviewViewModel::enqueueCompress,
                            onOpenCompressDrawer = reviewViewModel::openCompressDrawer,
                            onShuffleDay = viewModel::onShuffleFromReview,
                        )
                    } else {
                        GlassBackdropHost {
                            AppDockEffect(DockMode.Hidden)
                            SystemBarIcons(lightBackground = false)
                            Box(Modifier.fillMaxSize().background(DarkroomColors.Room))
                        }
                    }
                }
            }
        }

        RandomDayPhase.Empty -> {
            RandomDayEmptyScreen(onNavigateBack = onNavigateBack)
        }
    }
}

@Composable
private fun RandomDayEmptyScreen(onNavigateBack: () -> Unit) {
    SystemBarIcons(lightBackground = false)
    val back = rememberPredictiveBack(enabled = true, onBack = onNavigateBack)
    GlassBackdropHost {
        AppDockEffect(DockMode.Hidden)
        Box(
            modifier = Modifier
                .fillMaxSize()
                .predictiveBackdrop(back) { BackdropSnapshot.image }
                .predictiveShrink(back)
                .predictiveClip(back)
                .background(DarkroomColors.Room)
                .glassBackdropSource(),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .padding(top = Dimens.CoverTopBarPadTop, start = Dimens.ScreenSide, end = Dimens.ScreenSide)
                    .height(Dimens.GlassButton),
            ) {
                GlassIconButton(
                    onClick = onNavigateBack,
                    modifier = Modifier.align(Alignment.CenterStart),
                ) {
                    Icon(
                        imageVector = DarkroomIcons.Back,
                        contentDescription = stringResource(R.string.cd_back),
                        tint = DarkroomColors.Paper,
                        modifier = Modifier.size(Dimens.PlaybackSoundIcon),
                    )
                }
            }

            EmptyStateArea {
                Box(
                    modifier = Modifier
                        .size(72.dp)
                        .clip(CircleShape)
                        .background(DarkroomColors.Tray)
                        .border(Dimens.Hairline, DarkroomColors.Rim, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = DarkroomIcons.Dice,
                        contentDescription = null,
                        tint = DarkroomColors.Dim,
                        modifier = Modifier.size(32.dp),
                    )
                }
                Spacer(Modifier.height(20.dp))
                EmptyTitleAndBody(
                    title = stringResource(R.string.random_day_empty_title),
                    body = stringResource(R.string.random_day_empty_body),
                )
                PaperButton(
                    text = stringResource(R.string.back_to_photos),
                    onClick = onNavigateBack,
                )
            }
        }
    }
}
