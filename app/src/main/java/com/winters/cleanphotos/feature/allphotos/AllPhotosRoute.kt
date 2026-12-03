package com.winters.cleanphotos.feature.allphotos

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.core.app.ActivityCompat
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.winters.cleanphotos.core.navigation.NavRoutes
import com.winters.cleanphotos.core.permission.PermissionChecker
import com.winters.cleanphotos.domain.model.PlaceName
import com.winters.cleanphotos.feature.language.LanguageViewModel
import com.winters.cleanphotos.feature.similar.SimilarViewModel

/** 相似比对只在停稳到相似时开始。左右滑露出相似页不算。 */
internal fun similarScanStartsOn(scope: LibraryScope): Boolean = scope == LibraryScope.Similar

private class PhotosLeaveCapture {
    var fn: () -> Unit = {}
}

@Composable
fun AllPhotosRoute(
    onNavigateToReview: (photoId: Long, sortOrder: String, filterMode: String, unseenOnly: Boolean, unfiledOnly: Boolean) -> Unit,
    onNavigateToRandomDay: (seedDayKey: String?, seedPlace: PlaceName?) -> Unit,
    onNavigateToTrash: () -> Unit,
    onNavigateToSimilar: (groupKey: String, photoId: Long) -> Unit,
    navController: NavHostController,
    viewModel: AllPhotosViewModel = hiltViewModel(),
    similarViewModel: SimilarViewModel = hiltViewModel(),
    languageViewModel: LanguageViewModel = hiltViewModel(),
) {
    val currentLanguage by languageViewModel.current.collectAsStateWithLifecycle()
    var showLanguageSheet by rememberSaveable { mutableStateOf(false) }
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val selection by viewModel.selection.collectAsStateWithLifecycle()
    val similarState by similarViewModel.uiState.collectAsStateWithLifecycle()
    val inviteBanner by viewModel.randomDayInvite.collectAsStateWithLifecycle()
    val context = LocalContext.current
    // 拒绝且系统不再弹窗：主按钮改为「去系统设置开启」（interaction.md）
    var permanentlyDenied by rememberSaveable { mutableStateOf(false) }

    val permissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestMultiplePermissions()
    ) { _ ->
        val granted = PermissionChecker.hasPhotoPermission(context)
        if (!granted) {
            val activity = context as? Activity
            permanentlyDenied = activity != null &&
                !ActivityCompat.shouldShowRequestPermissionRationale(activity, PermissionChecker.getRequiredPermission())
        }
        viewModel.onPermissionResult(granted)
    }

    val pendingFilingSenderLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.StartIntentSenderForResult(),
    ) { result ->
        viewModel.onPendingFilingApprovalResult(result.resultCode == Activity.RESULT_OK)
    }
    val pendingFilingWriteLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission(),
    ) { granted ->
        viewModel.onPendingFilingApprovalResult(granted)
    }
    LaunchedEffect(viewModel) {
        viewModel.pendingFilingEffects.collect { effect ->
            when (effect) {
                is PendingFilingEffect.LaunchSystemAction ->
                    pendingFilingSenderLauncher.launch(IntentSenderRequest.Builder(effect.request.intentSender).build())
                PendingFilingEffect.RequestWritePermission ->
                    pendingFilingWriteLauncher.launch(Manifest.permission.WRITE_EXTERNAL_STORAGE)
            }
        }
    }

    LaunchedEffect(uiState.scope) {
        if (similarScanStartsOn(uiState.scope)) similarViewModel.start()
    }

    LifecycleResumeEffect(Unit) {
        viewModel.recheckPermission()
        languageViewModel.refresh()
        onPauseOrDispose { }
    }

    // 离开照片页就收起那年今天，并把「全部」放回日期分组。旋转时 Activity 正在改配置，ViewModel 还在，都留着。
    DisposableEffect(viewModel) {
        onDispose {
            val activity = context as? Activity
            if (activity?.isChangingConfigurations != true) viewModel.onLeavePhotosPage()
        }
    }

    // ON_STOP 在导航改目的地时同步发生，组合还在，网格下标也还没存。旋转和退到后台时目的地仍是照片页，不记。
    val leaveCapture = remember { PhotosLeaveCapture() }
    val lifecycleOwner = LocalLifecycleOwner.current
    DisposableEffect(lifecycleOwner, navController) {
        val observer = LifecycleEventObserver { _, event ->
            if (event != Lifecycle.Event.ON_STOP) return@LifecycleEventObserver
            val activity = context as? Activity
            if (activity?.isChangingConfigurations == true) return@LifecycleEventObserver
            if (navController.currentDestination?.route == NavRoutes.ALL_PHOTOS) return@LifecycleEventObserver
            leaveCapture.fn()
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    AllPhotosScreen(
        uiState = uiState,
        permanentlyDenied = permanentlyDenied,
        onRequestPermission = {
            if (permanentlyDenied) {
                context.startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)),
                )
            } else {
                permissionLauncher.launch(PermissionChecker.requestPermissions())
            }
        },
        onPhotoClick = { photoId ->
            onNavigateToReview(
                photoId,
                uiState.reviewSortOrder.name,
                uiState.scope.toFilterMode().name,
                uiState.unseenOnly,
                uiState.unfiledOnly,
            )
        },
        onTrashClick = onNavigateToTrash,
        onSortOrderChanged = viewModel::onSortOrderChanged,
        onScopeChanged = viewModel::onScopeChanged,
        onShowUnseenChanged = viewModel::onShowUnseenChanged,
        onShowUnfiledChanged = viewModel::onShowUnfiledChanged,
        onCommitPendingFilings = viewModel::onCommitPendingFilings,
        onDiscardPendingFilings = viewModel::onDiscardPendingFilings,
        onDismissPendingFilingMessage = viewModel::dismissPendingFilingMessage,
        onViewModeChanged = viewModel::onViewModeChanged,
        onToggleDayExpanded = viewModel::onToggleDayExpanded,
        similarState = similarState,
        onSimilarOpen = onNavigateToSimilar,
        onSimilarCommit = { similarViewModel.onCommit(it) },
        onSimilarRetry = similarViewModel::start,
        onSimilarUndo = similarViewModel::onUndo,
        onSimilarUndoExpired = similarViewModel::onUndoExpired,
        selection = selection,
        currentLanguage = currentLanguage,
        showLanguageSheet = showLanguageSheet,
        // 所有系统版本一律用 App 内弹层；不跳系统语言设置（部分 ROM 会落到「添加系统语言」页）
        onLanguageClick = { showLanguageSheet = true },
        onLanguageSelected = { language ->
            // 先关弹层再切：8–12 切换会重建 Activity，保存下来的必须是关闭状态
            showLanguageSheet = false
            languageViewModel.select(language)
        },
        onDismissLanguageSheet = { showLanguageSheet = false },
        registerLeaveCapture = { leaveCapture.fn = it },
        inviteBanner = inviteBanner,
        onRandomDayClick = {
            viewModel.onDismissRandomDayInvite()
            onNavigateToRandomDay(null, null)
        },
        onInviteOpen = { banner ->
            viewModel.onDismissRandomDayInvite()
            onNavigateToRandomDay(banner.candidate.dayKey, banner.place)
        },
        onInviteDismiss = viewModel::onDismissRandomDayInvite,
        selectionActions = remember(viewModel) {
            PhotoSelectionActions(
                onLongPress = viewModel::onLongPressPhoto,
                onSwipeStart = viewModel::onStartSwipeSelect,
                onDrag = viewModel::onDragSelect,
                onDragEnd = viewModel::onDragSelectEnd,
                onToggle = viewModel::onToggleSelection,
                onToggleDay = viewModel::onToggleDay,
                onExit = viewModel::onExitSelection,
                onFavorite = viewModel::onBatchFavorite,
                onMoveToTrash = viewModel::onBatchMoveToTrash,
                onUndo = viewModel::onUndoBatch,
                onUndoExpired = viewModel::onUndoExpired,
            )
        },
        onSelectedVideosForCompress = viewModel::selectedVideosForCompress,
        onInspectCompress = viewModel::inspectCompress,
        onConfirmBatchCompress = viewModel::onConfirmBatchCompress,
    )
}
