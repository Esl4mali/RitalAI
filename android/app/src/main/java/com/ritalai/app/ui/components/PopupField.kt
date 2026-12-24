package com.ritalai.app.ui.components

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
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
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
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        placeholder = { Text(hint, color = colors.textSecondary, fontSize = 13.sp) },
        leadingIcon = leadingIcon?.let { icon ->
            { Icon(icon, null, tint = colors.textSecondary, modifier = Modifier.size(RitalTokens.IconSize)) }
        },
        trailingIcon = onSend?.let { send ->
            {
                IconButton(onClick = send, enabled = value.isNotBlank()) {
                    Icon(Icons.AutoMirrored.Outlined.Send, l10n.send, tint = colors.accent)
                }
            }
        },
        singleLine = maxLines == 1,
        maxLines = maxLines,
        keyboardOptions = KeyboardOptions(imeAction = if (onSend != null) ImeAction.Send else ImeAction.Default),
        keyboardActions = KeyboardActions(onSend = { onSend?.invoke() }),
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
