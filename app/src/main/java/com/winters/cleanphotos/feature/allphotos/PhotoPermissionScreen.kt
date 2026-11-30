package com.winters.cleanphotos.feature.allphotos

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomText
import com.winters.cleanphotos.core.design.DevelopingPrintsArt
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.PrimaryButton

/** 首次授权。示意相纸用打包图片，拒绝且不再询问时由主按钮打开系统设置。 */
@Composable
fun PhotoPermissionScreen(permanentlyDenied: Boolean, onRequest: () -> Unit, modifier: Modifier = Modifier) {
    Column(
        modifier.fillMaxSize().background(DarkroomColors.Room).statusBarsPadding().navigationBarsPadding()
            .padding(horizontal = Dimens.PermSide),
    ) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
            DevelopingPrintsArt(
                left = painterResource(R.drawable.perm_print_left),
                center = painterResource(R.drawable.perm_print_center),
                right = painterResource(R.drawable.perm_print_right),
                modifier = Modifier.padding(top = 32.dp),
            )
            Text(stringResource(R.string.perm_title), style = DarkroomText.PermH4, modifier = Modifier.padding(top = 8.dp))
            Column(Modifier.padding(top = 24.dp)) {
                PermissionPromise(stringResource(R.string.perm_item1_title))
                Box(Modifier.fillMaxWidth().height(Dimens.Hairline).background(DarkroomColors.Rim))
                PermissionPromise(stringResource(R.string.perm_item2_title))
            }
        }
        PrimaryButton(
            text = stringResource(if (permanentlyDenied) R.string.perm_open_settings else R.string.perm_allow),
            onClick = onRequest,
            modifier = Modifier.padding(top = 16.dp, bottom = Dimens.PermGoBottom),
        )
    }
}

@Composable
private fun PermissionPromise(text: String) {
    Box(Modifier.fillMaxWidth().heightIn(min = Dimens.MinTouch), contentAlignment = Alignment.CenterStart) {
        Text(text, style = DarkroomText.PermItemTitle)
    }
}
