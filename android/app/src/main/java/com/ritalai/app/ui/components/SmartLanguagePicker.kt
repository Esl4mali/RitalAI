package com.ritalai.app.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PushPin
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.PushPin
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.ui.theme.LocalRitalColors

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SmartLanguagePickerSheet(
    selected: TranslationLanguage,
    pinned: List<TranslationLanguage>,
    uiLanguage: AppLanguage,
    l10n: L10n,
    onSelect: (TranslationLanguage) -> Unit,
    onTogglePin: (TranslationLanguage) -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = LocalRitalColors.current
    var query by remember { mutableStateOf("") }
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    val filtered = remember(query) {
        TranslationLanguage.entries.filter { it.matchesSearch(query) }
    }
    val pinnedMatches = remember(filtered, pinned) {
        filtered.filter { it in pinned }
    }
    val otherMatches = remember(filtered, pinned) {
        filtered.filterNot { it in pinned }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.surface.copy(alpha = 0.98f),
        contentColor = colors.textPrimary,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .imePadding()
                .padding(horizontal = 16.dp)
                .padding(bottom = 24.dp),
        ) {
            Text(
                text = l10n.pickLanguage,
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold,
                color = colors.textPrimary,
            )
            Spacer(Modifier.height(10.dp))
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                placeholder = { Text(l10n.searchLanguages, fontSize = 13.sp, color = colors.textSecondary) },
                leadingIcon = { Icon(Icons.Outlined.Search, null, tint = colors.textSecondary) },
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
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 420.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                if (pinnedMatches.isNotEmpty()) {
                    item {
                        Text(
                            text = l10n.pinnedLanguages,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = colors.accent,
                            modifier = Modifier.padding(vertical = 4.dp),
                        )
                    }
                    items(pinnedMatches, key = { "pin_${it.rawValue}" }) { lang ->
                        LanguageRow(lang, lang == selected, true, uiLanguage, { onSelect(lang); onDismiss() }, { onTogglePin(lang) })
                    }
                }
                if (otherMatches.isNotEmpty()) {
                    item {
                        Text(
                            text = l10n.allLanguages,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = colors.textSecondary,
                            modifier = Modifier.padding(top = 8.dp, bottom = 4.dp),
                        )
                    }
                    items(otherMatches, key = { "all_${it.rawValue}" }) { lang ->
                        LanguageRow(lang, lang == selected, false, uiLanguage, { onSelect(lang); onDismiss() }, { onTogglePin(lang) })
                    }
                }
                if (pinnedMatches.isEmpty() && otherMatches.isEmpty()) {
                    item {
                        Text(
                            text = l10n.noResults,
                            color = colors.textSecondary,
                            fontSize = 13.sp,
                            modifier = Modifier.padding(vertical = 20.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun LanguageRow(
    lang: TranslationLanguage,
    isSelected: Boolean,
    isPinned: Boolean,
    uiLanguage: AppLanguage,
    onClick: () -> Unit,
    onTogglePin: () -> Unit,
) {
    val colors = LocalRitalColors.current
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (isSelected) colors.accent.copy(alpha = 0.14f) else colors.surfaceElevated)
            .border(0.8.dp, if (isSelected) colors.accent.copy(alpha = 0.6f) else colors.cardBorder, shape)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(lang.flagEmoji, fontSize = 20.sp)
        Spacer(Modifier.width(10.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = if (uiLanguage == AppLanguage.ARABIC) lang.arabicName else lang.englishName,
                color = colors.textPrimary,
                fontSize = 14.sp,
                fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
            )
            Text(
                text = "${lang.nativeName}  •  ${lang.isoCode.uppercase()}",
                color = colors.textSecondary,
                fontSize = 11.5.sp,
            )
        }
        if (isSelected) {
            Icon(Icons.Outlined.Check, null, tint = colors.accent, modifier = Modifier.size(18.dp))
        }
        IconButton(onClick = onTogglePin, modifier = Modifier.size(34.dp)) {
            Icon(
                imageVector = if (isPinned) Icons.Filled.PushPin else Icons.Outlined.PushPin,
                contentDescription = null,
                tint = if (isPinned) colors.accent else colors.textSecondary.copy(alpha = 0.6f),
                modifier = Modifier.size(17.dp),
            )
        }
    }
}
