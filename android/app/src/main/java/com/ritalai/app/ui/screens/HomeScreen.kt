package com.ritalai.app.ui.screens

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.AutoFixHigh
import androidx.compose.material.icons.outlined.FormatQuote
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Mood
import androidx.compose.material.icons.outlined.ShortText
import androidx.compose.material.icons.outlined.Spellcheck
import androidx.compose.material.icons.outlined.UnfoldMore
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.RitalAccessibilityService
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.components.Lucide
import com.ritalai.app.ui.theme.LocalRitalColors

/** A null action is the history card. */
private class Tool(val action: WritingAction?, val icon: ImageVector, val ar: String, val en: String)

private val Tools = listOf(
    Tool(WritingAction.TRANSLATE, Lucide.Languages, "ترجم النص إلى لغة أخرى", "Translate the text into another language"),
    Tool(WritingAction.FIX_GRAMMAR, Icons.Outlined.Spellcheck, "صحّح الأخطاء الإملائية والنحوية", "Find and correct typos and grammar"),
    Tool(WritingAction.SMART_REPLY, Lucide.Reply, "اكتب رد على رسالة", "Generate a response to a message"),
    Tool(WritingAction.REWRITE, Lucide.WandSparkles, "أعد صياغة النص بأسلوب أفضل", "Rewrite text in a better way"),
    Tool(WritingAction.SUMMARIZE, Icons.Outlined.ShortText, "لخّص نص طويل في سطور", "Condense a longer piece of writing"),
    Tool(WritingAction.EXPLAIN, Lucide.Lightbulb, "اشرح النص ببساطة", "Explain the text simply"),
    Tool(WritingAction.TONE, Icons.Outlined.Mood, "غيّر نبرة الكلام", "Change the tone"),
    Tool(WritingAction.EXPAND, Icons.Outlined.UnfoldMore, "اجعل النص أطول وأكثر تفصيلًا", "Make text longer and more detailed"),
    Tool(WritingAction.ASK_AI, Lucide.MessageCircleQuestion, "اطلب أي شيء من الذكاء الاصطناعي", "Make a request to the AI"),
    Tool(null, Icons.Outlined.History, "ارجع إلى ما عملته من قبل", "See what you did before"),

)

/** Translation and the five after it; the rest wait behind "More". */
private const val MainTools = 6

private val Card = RoundedCornerShape(16.dp)

/** The start of the app: is the floating icon working, how to use it, and one card per tool. */
@Composable
fun HomeScreen(
    settings: RitalSettings,
    l10n: L10n,
    onTool: (WritingAction) -> Unit,
    onChat: () -> Unit,
    onHistory: () -> Unit,
    onSettings: () -> Unit,
    onEnableBubble: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalRitalColors.current
    val context = LocalContext.current
    val arabic = l10n.lang == AppLanguage.ARABIC
    fun t(ar: String, en: String) = if (arabic) ar else en

    var help by rememberSaveable { mutableStateOf(false) }
    var more by rememberSaveable { mutableStateOf(false) }
    // Permissions are granted in system settings, so look again on every return.
    var accessibility by remember { mutableStateOf(RitalAccessibilityService.isEnabled(context)) }
    var overlay by remember { mutableStateOf(SystemHelpers.canDrawOverlays(context)) }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        accessibility = RitalAccessibilityService.isEnabled(context)
        overlay = SystemHelpers.canDrawOverlays(context)
    }
    val iconOn = settings.showFloatingBubble && overlay
    val working = iconOn && accessibility

    Column(modifier.fillMaxSize().padding(horizontal = 16.dp)) {
        Column(
            modifier = Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(top = 16.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "RitalAI",
                    color = colors.textPrimary,
                    fontSize = 28.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.weight(1f).semantics { heading() },
                )
                Box(
                    Modifier.size(44.dp).clip(Card).background(colors.surfaceElevated)
                        .clickable(role = Role.Button, onClick = onSettings),
                    Alignment.Center,
                ) {
                    Icon(Lucide.Settings, contentDescription = l10n.navSettings, tint = colors.textPrimary, modifier = Modifier.size(22.dp))
                }
            }

            Column(
                Modifier.fillMaxWidth().clip(Card).border(1.dp, colors.cardBorder, Card).padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(t("حالة الخدمة", "Service status"), color = colors.textSecondary, fontSize = 13.sp)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(Modifier.size(9.dp).clip(CircleShape).background(if (working) colors.success else colors.warning))
                    Text(
                        if (working) t("تعمل", "Enabled") else t("متوقفة", "Disabled"),
                        color = colors.textPrimary,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
                Box(Modifier.fillMaxWidth().height(1.dp).background(colors.cardBorder))
                Text(
                    text = if (working) t("إيقاف الأيقونة العائمة", "Turn off the floating icon") else t("تفعيل", "Enable"),
                    color = Color(0xFF1A73E8),
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(role = Role.Button) {
                            when {
                                working -> onEnableBubble(false)
                                !iconOn -> onEnableBubble(true)
                                else -> RitalAccessibilityService.openSettings(context)
                            }
                        }
                        .padding(6.dp),
                )
            }

            Column(Modifier.fillMaxWidth().clip(Card).background(colors.surfaceElevated).animateContentSize()) {
                Line(t("كيف يعمل", "How it works")) { help = !help }
                if (help) {
                    Text(
                        t(
                            "١. فعّل الأيقونة العائمة وخدمة إمكانية الوصول.\n٢. اسحب الأيقونة فوق أي فقرة لتظهر القائمة.\n٣. اضغط الأيقونة لتسأل أو تكتب.\n٤. أو حدد نصًا واختر RitalAI.",
                            "1. Turn on the floating icon and accessibility.\n2. Drag the icon onto a paragraph for the menu.\n3. Tap the icon to ask or write.\n4. Or select text and pick RitalAI.",
                        ),
                        color = colors.textSecondary,
                        fontSize = 13.sp,
                        lineHeight = 23.sp,
                        modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 14.dp),
                    )
                }
            }

            Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
                val shown = (if (more) Tools else Tools.take(MainTools))
                    .filterNot { it.action != null && it.action in settings.disabledServices }
                val wide = shown.firstOrNull()?.takeIf { it.action == WritingAction.TRANSLATE }
                @Composable
                fun card(tool: Tool, modifier: Modifier, big: Boolean = false) {
                    val action = tool.action
                    val title = if (action == null) l10n.navHistory else {
                        settings.customServiceTitles[action.rawValue]?.takeIf { it.isNotBlank() } ?: l10n.actionTitle(action)
                    }
                    Column(
                        modifier.clip(Card).background(colors.surfaceElevated)
                            .clickable(role = Role.Button) { if (action == null) onHistory() else onTool(action) }
                            .padding(if (big) 14.dp else 10.dp),
                    ) {
                        Icon(tool.icon, contentDescription = null, tint = colors.textPrimary, modifier = Modifier.size(if (big) 26.dp else 19.dp))
                        Spacer(Modifier.height(6.dp))
                        Text(title, color = colors.textPrimary, fontSize = if (big) 16.sp else 12.5.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Spacer(Modifier.height(4.dp))
                        Text(t(tool.ar, tool.en), color = colors.textSecondary, fontSize = if (big) 12.sp else 10.5.sp, lineHeight = 15.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                }
                wide?.let { card(it, Modifier.fillMaxWidth(), big = true) }
                // A null entry is the "More" card.
                (shown.filterNot { it === wide } + null).chunked(3).forEach { row ->
                    Row(horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                        row.forEach { tool ->
                            val size = Modifier.weight(1f).heightIn(min = 104.dp)
                            if (tool != null) {
                                card(tool, size)
                            } else {
                                Box(
                                    size.clip(Card).border(1.dp, colors.cardBorder, Card).clickable(role = Role.Button) { more = !more },
                                    Alignment.Center,
                                ) {
                                    Text(if (more) l10n.less else l10n.more, color = colors.textSecondary, fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
                                }
                            }
                        }
                        repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
        }

        Row(
            Modifier.padding(bottom = 10.dp).fillMaxWidth().height(52.dp).clip(RoundedCornerShape(10.dp))
                .background(colors.surfaceElevated).clickable(role = Role.Button, onClick = onChat).padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(Lucide.MessageCircleQuestion, contentDescription = null, tint = colors.textSecondary, modifier = Modifier.size(24.dp))
            Text(t("اسأل الذكاء الاصطناعي", "Chat with AI"), color = colors.textSecondary, fontSize = 15.sp)
        }
    }
}

@Composable
private fun Line(title: String, onClick: () -> Unit) {
    val colors = LocalRitalColors.current
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onClick).heightIn(min = 52.dp).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, color = colors.textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null, tint = colors.textSecondary)
    }
}

/** The way home now that there is no bottom bar. */
@Composable
fun BackRow(title: String, label: String, onBack: () -> Unit) {
    val colors = LocalRitalColors.current
    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier.size(44.dp).clip(CircleShape).clickable(onClickLabel = label, role = Role.Button, onClick = onBack),
            Alignment.Center,
        ) {
            Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = label, tint = colors.textPrimary)
        }
        Text(title, color = colors.textPrimary, fontSize = 16.sp, fontWeight = FontWeight.Bold)
    }
}
