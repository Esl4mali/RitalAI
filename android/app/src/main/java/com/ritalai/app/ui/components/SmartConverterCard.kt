package com.ritalai.app.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.model.SmartContextDetection
import com.ritalai.app.core.model.SmartContextKind
import com.ritalai.app.ui.theme.LocalRitalColors

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SmartConverterCard(
    detection: SmartContextDetection,
    onCopy: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val shape = RoundedCornerShape(16.dp)

    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.accent.copy(alpha = 0.10f))
            .border(1.dp, colors.accent.copy(alpha = 0.35f), shape)
            .clickable { onCopy(detection.formattedResult) }
            .padding(12.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (detection.kind is SmartContextKind.HexColor) {
                Box(
                    modifier = Modifier
                        .size(28.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color(detection.kind.r, detection.kind.g, detection.kind.b))
                        .border(1.dp, Color.White.copy(alpha = 0.3f), RoundedCornerShape(8.dp)),
                )
                Spacer(Modifier.width(10.dp))
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(detection.title, color = colors.accent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                Text(
                    detection.subtitle,
                    color = colors.textPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                )
            }
            Icon(Icons.Outlined.ContentCopy, null, tint = colors.accent, modifier = Modifier.size(16.dp))
        }

        when (val kind = detection.kind) {
            is SmartContextKind.HexColor -> {
                Spacer(Modifier.height(6.dp))
                Text("${kind.hex}  •  ${kind.hslText}", color = colors.textSecondary, fontSize = 11.5.sp, fontFamily = FontFamily.Monospace)
            }
            is SmartContextKind.Currency -> {
                Spacer(Modifier.height(8.dp))
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    kind.conversions.forEach { item ->
                        Text(
                            text = item.formatted,
                            color = colors.textPrimary,
                            fontSize = 12.sp,
                            modifier = Modifier
                                .clip(RoundedCornerShape(8.dp))
                                .background(colors.surfaceElevated)
                                .clickable { onCopy(item.formatted) }
                                .padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                    }
                }
            }
            is SmartContextKind.FormattedJSON -> {
                Spacer(Modifier.height(6.dp))
                Text(
                    text = kind.pretty.take(260),
                    color = colors.textSecondary,
                    fontSize = 11.sp,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 5,
                )
            }
            else -> Unit
        }
    }
}
