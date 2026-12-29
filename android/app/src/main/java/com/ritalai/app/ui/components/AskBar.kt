package com.ritalai.app.ui.components

import kotlin.math.roundToInt
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.Easing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextDirection as ComposeTextDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.TextDirection
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.popup.PopupAnchor
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.system.SystemHelpers
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.WorkbenchUiState
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.Springs
import com.ritalai.app.ui.theme.accessibleAccent
import kotlinx.coroutines.launch

private val CloseEasing = CubicBezierEasing(0.45f, 0f, 0.2f, 1f)
private val SpinEasing = CubicBezierEasing(0.45f, 0.05f, 0.15f, 1f)
private val Bounce = Easing { Springs.bounce(it) }

/** Progress of one part of the motion that starts at [from] and lasts [length], both in 0..1. */
private fun part(t: Float, from: Float, length: Float) = ((t - from) / length).coerceIn(0f, 1f)

private fun frame(t: Float, at: FloatArray, values: FloatArray): Float {
    val i = at.indexOfLast { it <= t }.coerceIn(0, at.size - 2)
    return values[i] + (values[i + 1] - values[i]) * ((t - at[i]) / (at[i + 1] - at[i])).coerceIn(0f, 1f)
}

/** The mark of the 46dp floating icon over the 34dp one in the bar, so the first frame is the icon. */
private const val ICON_MARK_SCALE = (46f * 0.76f * 0.9f) / (34f * 0.69f)

private val SquashAt = floatArrayOf(0f, 0.18f, 0.42f, 0.66f, 1f)
private val SquashX = floatArrayOf(1f, 0.94f, 1.03f, 0.99f, 1f)
private val SquashY = floatArrayOf(1f, 1.1f, 0.93f, 1.03f, 1f)

/**
 * The floating icon itself turned into "ask or write": it starts where the icon is, stretches away
 * from that edge, and folds back into it.
 */
@Composable
fun AskBar(
    vm: MainViewModel,
    ui: WorkbenchUiState,
    settings: RitalSettings,
    l10n: L10n,
    anchor: PopupAnchor,
    startHidden: Boolean,
    isClosing: Boolean,
    /** Called with the first frame, so the floating icon can leave without a gap. */
    onShown: () -> Unit,
    onSignIn: () -> Unit,
    onClose: () -> Unit,
    onDismissed: () -> Unit,
) {
    val colors = menuColors()
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val reduceMotion = LocalReduceMotion.current
    val duration = (settings.motionSeconds * 1000).toInt()
    // Width and slide follow [shape], everything else follows the clock in [time].
    val shape = remember { Animatable(0f) }
    val time = remember { Animatable(0f) }
    var opening by remember { mutableStateOf(true) }
    var question by rememberSaveable { mutableStateOf("") }
    var cardHeight by remember { mutableIntStateOf(0) }
    /** How tall the bar was when it started to fold. */
    var foldFrom by remember { mutableIntStateOf(0) }
    val focus = remember { FocusRequester() }
    val streaming by vm.streamingOutput.collectAsStateWithLifecycle()
    val answer = if (ui.isLoading) streaming else ui.outputText.ifEmpty { streaming }

    LaunchedEffect(isClosing) {
        if (!isClosing) {
            opening = true
            withFrameNanos { }
            onShown()
            if (reduceMotion) {
                shape.snapTo(1f)
                time.snapTo(1f)
            } else {
                scope.launch { shape.animateTo(1f, tween(duration, easing = Bounce)) }
                time.animateTo(1f, tween(duration, easing = LinearEasing))
            }
            runCatching { focus.requestFocus() }
        } else {
            foldFrom = cardHeight
            opening = false
            if (!reduceMotion) {
                scope.launch { time.animateTo(0f, tween(duration * 7 / 10, easing = LinearEasing)) }
                shape.animateTo(0f, tween(duration * 7 / 10, easing = CloseEasing))
            }
            onDismissed()
        }
    }

    val accent = settings.effectiveIconRGB()
    val isDark = LocalRitalColors.current.isDark
    val logo = accessibleAccent(Color(accent.r, accent.g, accent.b), isDark, colors.bg)
    val direction = if (anchor.onRight) LayoutDirection.Rtl else LayoutDirection.Ltr

    BoxWithConstraints(
        modifier = Modifier.fillMaxSize().pointerInput(Unit) { detectTapGestures { onClose() } },
    ) {
        val density = LocalDensity.current
        val scale = settings.uiScale / 100f
        val full = (276.dp * scale).coerceAtMost(maxWidth - 6.dp)
        val bottomInset = with(density) {
            maxOf(WindowInsets.ime.getBottom(this), WindowInsets.safeDrawing.getBottom(this))
        }
        // The icon's window is 48dp and its top is a fraction of the screen, like the popup anchor.
        val iconTop = with(density) { (constraints.maxHeight * anchor.yFraction).roundToInt() + 1.dp.roundToPx() }
        val top = minOf(iconTop, constraints.maxHeight - bottomInset - cardHeight - with(density) { 8.dp.roundToPx() })
            .coerceAtLeast(0)
        val hidden = if (startHidden) 24f else 0f

        Column(
            modifier = Modifier
                .align(if (anchor.onRight) AbsoluteAlignment.TopRight else AbsoluteAlignment.TopLeft)
                .absoluteOffset(x = if (anchor.onRight) (-1).dp else 1.dp)
                .graphicsLayer {
                    translationX = (1f - shape.value) * hidden.dp.toPx() * if (anchor.onRight) 1f else -1f
                    // Leaves from the icon and returns to it, even when the keyboard pushed the bar up.
                    translationY = iconTop + (top - iconTop) * shape.value.coerceIn(0f, 1f)
                    alpha = settings.opacity
                    val centre = 23.dp.toPx()
                    transformOrigin = TransformOrigin(
                        (if (anchor.onRight) size.width - centre else centre) / size.width.coerceAtLeast(1f),
                        centre / size.height.coerceAtLeast(1f),
                    )
                    if (opening && !reduceMotion) {
                        scaleX = frame(time.value, SquashAt, SquashX)
                        scaleY = frame(time.value, SquashAt, SquashY)
                    }
                }
                .width((46.dp + (full - 46.dp) * shape.value).coerceIn(46.dp, maxWidth - 2.dp))
                .then(
                    if (opening) {
                        Modifier
                    } else {
                        val extra = with(density) { foldFrom.toDp() } - 46.dp
                        Modifier.heightIn(max = 46.dp + extra.coerceAtLeast(0.dp) * shape.value.coerceIn(0f, 1f))
                    }
                )
                .onSizeChanged { cardHeight = it.height }
                .shadow(12.dp * shape.value.coerceIn(0f, 1f), RoundedCornerShape(23.dp))
                .clip(RoundedCornerShape(23.dp))
                .background(colors.bg)
                .border(1.dp, colors.line, RoundedCornerShape(23.dp))
                // Taps inside must not reach the scrim.
                .pointerInput(Unit) { detectTapGestures { } },
        ) {
            CompositionLocalProvider(LocalLayoutDirection provides direction) {
                Row(
                    modifier = Modifier
                        .wrapContentWidth(Alignment.Start, unbounded = true)
                        .width(full)
                        .heightIn(min = 46.dp)
                        .padding(5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(36.dp)
                            .clip(CircleShape)
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                                onClickLabel = l10n.close,
                                onClick = onClose,
                            )
                            .graphicsLayer {
                                rotationZ = -360f * if (opening) SpinEasing.transform(time.value) else shape.value
                                val mark = ICON_MARK_SCALE + (1f - ICON_MARK_SCALE) * shape.value.coerceIn(0f, 1f)
                                scaleX = mark
                                scaleY = mark
                            },
                    ) {
                        RitalLogo(size = 34.dp, accentColor = logo, background = false)
                    }
                    val send = {
                        val q = question.trim()
                        if (q.isNotEmpty()) {
                            if (ui.conversation.isNotEmpty() && ui.outputText.isNotEmpty()) {
                                vm.sendFollowUp(q, isFastTask = true)
                            } else {
                                vm.runAction(WritingAction.ASK_AI, question = q, isFastTask = true)
                            }
                            question = ""
                        }
                    }
                    BasicTextField(
                        value = question,
                        onValueChange = { question = it },
                        singleLine = true,
                        textStyle = TextStyle(color = colors.text, fontSize = 13.sp, textDirection = ComposeTextDirection.Content),
                        cursorBrush = SolidColor(colors.text),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
                        keyboardActions = KeyboardActions(onSend = { send() }),
                        modifier = Modifier
                            .weight(1f)
                            .padding(horizontal = 10.dp, vertical = 6.dp)
                            .focusRequester(focus)
                            .graphicsLayer {
                                val t = if (opening) part(time.value, 0.45f, 0.5f) else shape.value
                                alpha = t
                                translationX = (1f - t) * 14.dp.toPx() * if (anchor.onRight) 1f else -1f
                            },
                        decorationBox = { field ->
                            Box {
                                if (question.isEmpty()) {
                                    Text(l10n.askBarHint, color = colors.muted, fontSize = 13.sp, maxLines = 1)
                                }
                                field()
                            }
                        },
                    )
                    VoiceButton(
                        l10n,
                        tint = colors.muted,
                        modifier = Modifier.size(30.dp).graphicsLayer { alpha = shape.value },
                    ) { question = appendSpoken(question, it) }
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(34.dp)
                            .graphicsLayer {
                                val t = if (opening) part(time.value, 0.65f, 0.35f) else shape.value
                                alpha = t
                                val grow = 0.4f + 0.6f * if (opening) Springs.bounce(t) else t
                                scaleX = grow
                                scaleY = grow
                            }
                            .clip(CircleShape)
                            .background(if (isDark) Color(0xFFE5E7EB) else Color(0xFF1B1E24))
                            .clickable(onClickLabel = if (ui.isLoading) l10n.stop else l10n.send) {
                                if (ui.isLoading) vm.stopActive() else send()
                            },
                    ) {
                        Icon(
                            if (ui.isLoading) Lucide.X else Lucide.ArrowUp,
                            contentDescription = if (ui.isLoading) l10n.stop else l10n.send,
                            tint = if (isDark) Color(0xFF111111) else Color.White,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }
            Column(
                modifier = Modifier
                    .wrapContentWidth(if (anchor.onRight) AbsoluteAlignment.Right else AbsoluteAlignment.Left, unbounded = true)
                    .width(full)
                    .graphicsLayer { alpha = if (opening) 1f else shape.value },
            ) {
                when {
                    ui.awaitingFreeConsent -> Box(Modifier.padding(8.dp)) {
                        FreeSourceConsent(l10n, onUseFree = vm::acceptFreeSource, onSignIn = onSignIn)
                    }
                    ui.isLoading && answer.isEmpty() -> Box(Modifier.fillMaxWidth().padding(10.dp), Alignment.Center) {
                        CircularProgressIndicator(color = colors.muted, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
                    }
                    answer.isNotEmpty() -> {
                        val rtl = LanguageDetector.writingDirection(answer.take(256), settings.uiLanguage) == TextDirection.RTL
                        CompositionLocalProvider(LocalLayoutDirection provides if (rtl) LayoutDirection.Rtl else LayoutDirection.Ltr) {
                            SelectionContainer {
                                Text(
                                    answer,
                                    color = colors.text,
                                    fontSize = 13.sp,
                                    lineHeight = 22.sp,
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .heightIn(max = 180.dp)
                                        .verticalScroll(rememberScrollState())
                                        .padding(horizontal = 16.dp, vertical = 6.dp),
                                )
                            }
                        }
                        if (!ui.isLoading) {
                            Icon(
                                Lucide.Copy,
                                contentDescription = l10n.copy,
                                tint = colors.muted,
                                modifier = Modifier
                                    .padding(start = 8.dp, bottom = 4.dp)
                                    .size(32.dp)
                                    .clip(CircleShape)
                                    .clickable { SystemHelpers.copyToClipboard(context, answer) }
                                    .padding(8.dp),
                            )
                        }
                    }
                }
                ui.errorMessage?.let {
                    Text(it, color = LocalRitalColors.current.danger, fontSize = 12.5.sp, modifier = Modifier.padding(12.dp))
                }
            }
        }
    }
}
