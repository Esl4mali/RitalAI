package com.ritalai.app.ui.screens

import com.ritalai.app.ui.components.VoiceButton
import com.ritalai.app.ui.components.appendSpoken
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.HistoryItem
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.components.RitalPopupDialog
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens

@Composable
fun HistoryScreen(
    items: List<HistoryItem>,
    l10n: L10n,
    onSelect: (HistoryItem) -> Unit,
    onDelete: (String) -> Unit,
    onClearAll: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val haptic = LocalHapticFeedback.current
    val context = LocalContext.current
    var query by remember { mutableStateOf("") }
    var showClearConfirm by remember { mutableStateOf(false) }

    val filtered = remember(items, query) {
        val q = query.trim().lowercase()
        if (q.isEmpty()) items
        else items.filter { it.inputText.lowercase().contains(q) || it.outputText.lowercase().contains(q) }
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = 16.dp, vertical = 12.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = l10n.navHistory,
                color = colors.textPrimary,
                fontSize = 22.sp,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.semantics { heading() },
            )
            if (items.isNotEmpty()) {
                TextButton(
                    onClick = { showClearConfirm = true },
                    modifier = Modifier.defaultMinSize(minHeight = RitalTokens.TouchTarget),
                ) {
                    Text(l10n.clearHistory, color = colors.danger, fontSize = 12.5.sp)
                }
            }
        }

        Spacer(Modifier.height(8.dp))
        OutlinedTextField(
            value = query,
            onValueChange = { query = it },
            placeholder = { Text(l10n.search, color = colors.textSecondary, fontSize = 13.sp) },
            leadingIcon = { Icon(Icons.Outlined.Search, null, tint = colors.textSecondary) },
            trailingIcon = { VoiceButton(l10n, tint = colors.textSecondary) { query = appendSpoken(query, it) } },
            singleLine = true,
            shape = RoundedCornerShape(14.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedBorderColor = colors.accent,
                unfocusedBorderColor = colors.cardBorder,
                focusedTextColor = colors.textPrimary,
                unfocusedTextColor = colors.textPrimary,
            ),
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(Modifier.height(12.dp))
        if (filtered.isEmpty()) {
            Text(l10n.noHistoryYet, color = colors.textSecondary, fontSize = 14.sp, modifier = Modifier.padding(top = 24.dp))
        } else {
            val motionSpec = RitalTokens.motion<Float>()
            val placementSpec = RitalTokens.motion<androidx.compose.ui.unit.IntOffset>()
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                contentPadding = PaddingValues(bottom = 16.dp),
            ) {
                items(filtered, key = { it.id }) { item ->
                    val action = WritingAction.fromRaw(item.actionRaw)
                    val label = action?.let { l10n.actionTitle(it) } ?: item.actionRaw
                    Column(
                        modifier = Modifier
                            .then(
                                if (reduceMotion) Modifier
                                else Modifier.animateItem(
                                    fadeInSpec = motionSpec,
                                    placementSpec = placementSpec,
                                    fadeOutSpec = motionSpec,
                                )
                            )
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(16.dp))
                            .background(colors.surface)
                            .border(0.8.dp, colors.cardBorder, RoundedCornerShape(16.dp))
                            .clickable(role = Role.Button) { onSelect(item) }
                            .padding(12.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(label, color = colors.accent, fontSize = 11.5.sp, fontWeight = FontWeight.Bold)
                            Row(horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS)) {
                                IconButton(onClick = {
                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    SystemHelpers.copyToClipboard(context, item.outputText)
                                }) {
                                    Icon(Icons.Outlined.ContentCopy, l10n.copy, tint = colors.textSecondary, modifier = Modifier.size(18.dp))
                                }
                                IconButton(onClick = { onDelete(item.id) }) {
                                    Icon(Icons.Outlined.DeleteOutline, l10n.delete, tint = colors.danger, modifier = Modifier.size(18.dp))
                                }
                            }
                        }
                        Text(
                            text = item.inputText,
                            color = colors.textSecondary,
                            fontSize = 12.5.sp,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Spacer(Modifier.height(4.dp))
                        Text(
                            text = item.outputText,
                            color = colors.textPrimary,
                            fontSize = 13.5.sp,
                            maxLines = 3,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }

    if (showClearConfirm) {
        val promptText = if (l10n.lang == AppLanguage.ARABIC) {
            "سيتم حذف جميع عناصر السجل نهائياً من هذا الجهاز. هل تريد المتابعة؟"
        } else {
            "All saved history items on this device will be permanently removed. Continue?"
        }
        RitalPopupDialog(
            title = l10n.clearHistory,
            l10n = l10n,
            onDismiss = { showClearConfirm = false },
            confirmLabel = l10n.clearHistory,
            onConfirm = {
                showClearConfirm = false
                onClearAll()
            },
        ) {
            Text(
                text = promptText,
                color = colors.textPrimary,
                fontSize = 14.sp,
                modifier = Modifier.padding(horizontal = 8.dp),
            )
        }
    }
}
