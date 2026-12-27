package com.ritalai.app.ui.components

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.FastOutLinearInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.popup.PopupAnchor
import com.ritalai.app.core.popup.PopupBounds
import com.ritalai.app.core.popup.PopupPlacement
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens
import kotlinx.coroutines.delay

/** Flush to the screen edge when the bubble morphs into the popup bar. */
private val PopupMargin = 8.dp
private val BubbleReach = PopupMargin

/**
 * The one surface every popup and dialog of the app is drawn on.
 * [inline] is for the main screen, which already scrolls and needs no shadow.
 * [scrollable] can be disabled for dialogs that embed a LazyColumn directly.
 */
@Composable
fun RitalPopup(
    modifier: Modifier = Modifier,
    inline: Boolean = false,
    scrollable: Boolean = !inline,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = LocalRitalColors.current
    val shape = RitalTokens.PopupShape
    Box(
        modifier = modifier
            .shadow(if (inline) 0.dp else 12.dp, shape)
            .clip(shape)
            .background(colors.background)
            .background(colors.surface)
            .border(1.dp, colors.cardBorder, shape)
            .pointerInput(Unit) { detectTapGestures { } }
            .animateContentSize(RitalTokens.motion()),
    ) {
        Column(
            modifier = Modifier
                .then(if (scrollable) Modifier.verticalScroll(rememberScrollState()) else Modifier)
                .padding(RitalTokens.SpaceS),
            verticalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
            content = content,
        )
    }
}

/**
 * Full-window host that puts a [RitalPopup] beside the bubble, or at the bottom centre without an [anchor].
 * [content] receives the width it can use.
 */
@Composable
fun RitalPopupHost(
    anchor: PopupAnchor?,
    isFullScreen: Boolean,
    isClosing: Boolean = false,
    payloadId: Long = 0L,
    onDismiss: () -> Unit,
    content: @Composable ColumnScope.(availableWidth: Dp) -> Unit,
) {
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    val insets = WindowInsets.safeDrawing
    val motion = RitalTokens.motion<Float>()
    val reduceMotion = LocalReduceMotion.current
    var dismissRequested by remember(payloadId, anchor, isClosing) { mutableStateOf(false) }
    val closing = dismissRequested || isClosing
    var shown by remember(payloadId) { mutableStateOf(reduceMotion) }
    LaunchedEffect(payloadId) { shown = true }
    LaunchedEffect(closing, payloadId) {
        if (closing) {
            if (!reduceMotion) delay(135L)
            onDismiss()
        }
    }
    val progress by animateFloatAsState(
        targetValue = if (shown && !closing) 1f else 0f,
        animationSpec = if (closing) {
            tween(durationMillis = if (reduceMotion) 0 else 130, easing = FastOutLinearInEasing)
        } else {
            motion
        },
        label = "popupMorph",
    )

    val sideAnchor = anchor.takeUnless { isFullScreen }
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .pointerInput(onDismiss, reduceMotion) {
                detectTapGestures {
                    if (reduceMotion) onDismiss() else dismissRequested = true
                }
            },
    ) {
        val cap = if (isFullScreen) Int.MAX_VALUE else with(density) { RitalTokens.PopupMaxWidth.roundToPx() }
        val availableWidth = with(density) {
            PopupPlacement.maxWidth(
                popupBounds(insets, direction, constraints.maxWidth, constraints.maxHeight),
                sideAnchor,
                cap,
            ).toDp()
        }
        Layout(
            content = {
                RitalPopup(
                    modifier = Modifier.graphicsLayer {
                        val clampedAlpha = progress.coerceIn(0f, 1f)
                        alpha = clampedAlpha
                        if (reduceMotion) {
                            scaleX = 1f
                            scaleY = 1f
                            translationX = 0f
                        } else if (sideAnchor != null) {
                            scaleX = (0.22f + 0.78f * progress).coerceAtLeast(0.01f)
                            scaleY = (0.55f + 0.45f * progress).coerceAtLeast(0.01f)
                            translationX = (1f - clampedAlpha) * with(density) { 10.dp.toPx() } *
                                if (sideAnchor.onRight) 1f else -1f
                            transformOrigin = if (sideAnchor.onRight) {
                                TransformOrigin(1f, 0.22f)
                            } else {
                                TransformOrigin(0f, 0.22f)
                            }
                        } else {
                            val scale = (0.86f + 0.14f * progress).coerceAtLeast(0.01f)
                            scaleX = scale
                            scaleY = scale
                            transformOrigin = TransformOrigin(0.5f, 1f)
                        }
                    },
                ) { content(availableWidth) }
            },
        ) { measurables, outer ->
            val bounds = popupBounds(insets, direction, outer.maxWidth, outer.maxHeight)
            val maxWidth = PopupPlacement.maxWidth(bounds, sideAnchor, cap)
            val maxHeight = PopupPlacement.maxHeight(bounds)
            val popup = measurables.first().measure(
                Constraints(
                    minWidth = if (isFullScreen) maxWidth else 0,
                    maxWidth = maxWidth,
                    minHeight = if (isFullScreen) maxHeight else 0,
                    maxHeight = maxHeight,
                )
            )
            layout(outer.maxWidth, outer.maxHeight) {
                val (x, y) = PopupPlacement.place(bounds, sideAnchor, popup.width, popup.height)
                popup.place(x, y)
            }
        }
    }
}

private fun Density.popupBounds(
    insets: WindowInsets,
    direction: LayoutDirection,
    width: Int,
    height: Int,
) = PopupBounds(
    width = width,
    height = height,
    left = insets.getLeft(this, direction),
    top = insets.getTop(this),
    right = insets.getRight(this, direction),
    bottom = insets.getBottom(this),
    margin = PopupMargin.roundToPx(),
    bubbleReach = BubbleReach.roundToPx(),
)

/** Centred variant for the main app: same surface, same scrim behaviour, optional confirm button. */
@Composable
fun RitalPopupDialog(
    title: String,
    l10n: L10n,
    onDismiss: () -> Unit,
    confirmLabel: String? = null,
    onConfirm: () -> Unit = {},
    scrollable: Boolean = true,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = LocalRitalColors.current
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .pointerInput(onDismiss) { detectTapGestures { onDismiss() } }
                .windowInsetsPadding(WindowInsets.safeDrawing)
                .padding(RitalTokens.SpaceL),
            contentAlignment = Alignment.Center,
        ) {
            RitalPopup(
                modifier = Modifier.widthIn(max = RitalTokens.PopupMaxWidth).fillMaxWidth(),
                scrollable = scrollable,
            ) {
                Text(
                    text = title,
                    color = colors.textPrimary,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .padding(horizontal = RitalTokens.SpaceS, vertical = RitalTokens.SpaceXs)
                        .semantics { heading() },
                )
                content()
                Row(modifier = Modifier.align(Alignment.End), horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS)) {
                    TextButton(onClick = onDismiss) {
                        Text(if (confirmLabel == null) l10n.close else l10n.cancel, color = colors.textSecondary)
                    }
                    if (confirmLabel != null) {
                        TextButton(onClick = onConfirm) { Text(confirmLabel, color = colors.accent) }
                    }
                }
            }
        }
    }
}
