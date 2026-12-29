package com.ritalai.app.ui.components

import androidx.compose.foundation.layout.Row
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens

/** Text field of the popups and dialogs. With [onSend] it gets a send button and keyboard action. */
@Composable
fun PopupField(
    value: String,
    onValueChange: (String) -> Unit,
    hint: String,
    l10n: L10n,
    modifier: Modifier = Modifier,
    maxLines: Int = 1,
    leadingIcon: ImageVector? = null,
    onSend: (() -> Unit)? = null,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val view = LocalView.current
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        placeholder = {
            Text(
                text = hint,
                color = colors.textSecondary,
                fontSize = 13.sp,
                maxLines = if (maxLines == 1) 1 else 2,
                overflow = TextOverflow.Ellipsis,
            )
        },
        leadingIcon = leadingIcon?.let { icon ->
            { Icon(icon, null, tint = colors.textSecondary, modifier = Modifier.size(RitalTokens.IconSize)) }
        },
        trailingIcon = {
            Row {
                VoiceButton(l10n, tint = colors.textSecondary) { onValueChange(appendSpoken(value, it)) }
                if (onSend != null) {
                    val send = onSend
                        val canSend = value.isNotBlank()
                        IconButton(
                            onClick = {
                                RitalTokens.hapticTick(view)
                                send()
                            },
                            enabled = canSend,
                        ) {
                            AnimatedContent(
                                targetState = canSend,
                                transitionSpec = {
                                    if (reduceMotion) {
                                        RitalTokens.reducedFadeEnter() togetherWith RitalTokens.reducedFadeExit()
                                    } else {
                                        (scaleIn(RitalTokens.snappySpec(false), initialScale = 0.82f) +
                                            fadeIn(RitalTokens.effectsSpec(false))) togetherWith
                                            (scaleOut(RitalTokens.exitSpec(false), targetScale = 0.82f) +
                                                fadeOut(RitalTokens.exitSpec(false)))
                                    }
                                },
                                label = "sendBtnMorph",
                            ) { enabled ->
                                Icon(
                                    imageVector = Icons.AutoMirrored.Outlined.Send,
                                    contentDescription = l10n.send,
                                    tint = if (enabled) colors.accent else colors.textSecondary.copy(alpha = 0.45f),
                                )
                            }
                        }
                }
            }
        },
        singleLine = maxLines == 1,
        maxLines = maxLines,
        keyboardOptions = KeyboardOptions(imeAction = if (onSend != null) ImeAction.Send else ImeAction.Default),
        keyboardActions = KeyboardActions(onSend = {
            if (onSend != null && value.isNotBlank()) {
                RitalTokens.hapticTick(view)
                onSend()
            }
        }),
        shape = RitalTokens.TileShape,
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = colors.accent,
            unfocusedBorderColor = colors.cardBorder,
            focusedTextColor = colors.textPrimary,
            unfocusedTextColor = colors.textPrimary,
            cursorColor = colors.accent,
        ),
        modifier = modifier,
    )
}
