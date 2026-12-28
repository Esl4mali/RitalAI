package com.ritalai.app.ui.components

import com.ritalai.app.ui.theme.Springs
import androidx.compose.runtime.withFrameNanos
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.Animatable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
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
import com.ritalai.app.system.FloatingBubbleService
import com.ritalai.app.ui.theme.LocalReduceMotion
import com.ritalai.app.ui.theme.LocalRitalColors
import com.ritalai.app.ui.theme.RitalTokens
import kotlinx.coroutines.delay

/** How solid the floating popups are, from the user's settings. */
val LocalUiOpacity = staticCompositionLocalOf { 1f }

/** Flush to the screen edge when the bubble morphs into the popup bar. */
private val PopupMargin = 8.dp
private val BubbleReach = PopupMargin

private class PopupPlacementHolder(
    var topPx: Float = 0f,
    var heightPx: Float = 1f,
    var windowHeightPx: Float = 1f,
)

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
    animateSize: Boolean = true,
    /** The solid card of the quick menu, instead of the themed glass surface. */
    menu: MenuColors? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = LocalRitalColors.current
    val reduceMotion = LocalReduceMotion.current
    val shape = if (menu != null) RoundedCornerShape(20.dp) else RitalTokens.PopupShape
    val opacity = if (inline) 1f else LocalUiOpacity.current
    Box(
        modifier = modifier
            .graphicsLayer { alpha = opacity }
            .shadow(if (inline) 0.dp else 12.dp, shape)
            .clip(shape)
            // Keep only the semantic surface color so Glass/Liquid Glass translucency shows through.
            .background(menu?.bg ?: colors.surface)
            .border(1.dp, menu?.line ?: colors.cardBorder, shape)
            .then(
                if (animateSize && !reduceMotion) {
                    Modifier.animateContentSize(RitalTokens.spatialSpec(false))
                } else {
                    Modifier
                }
            ),
    ) {
        Column(
            modifier = Modifier
                .then(if (scrollable) Modifier.verticalScroll(rememberScrollState()) else Modifier)
                .padding(if (menu != null) 10.dp else RitalTokens.SpaceS),
            verticalArrangement = Arrangement.spacedBy(if (menu != null) 0.dp else RitalTokens.SpaceS),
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
    backProgress: Float = 0f,
    onSwipeDismiss: (() -> Unit)? = null,
    menu: MenuColors? = null,
    /** The motion speed from the settings; opening and closing are fractions of it. */
    motionSeconds: Float = 0.9f,
    content: @Composable ColumnScope.(availableWidth: Dp) -> Unit,
) {
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    val view = LocalView.current
    val insets = WindowInsets.safeDrawing
    val reduceMotion = LocalReduceMotion.current
    var dismissRequested by remember(payloadId, anchor, isClosing) { mutableStateOf(false) }
    val closing = dismissRequested || isClosing
    // Runs on a linear clock; opening and closing shape it differently below.
    val progress = remember(payloadId) { Animatable(if (reduceMotion) 1f else 0f) }
    var dragOffsetY by remember(payloadId, isFullScreen) { mutableFloatStateOf(0f) }
    var isDraggingDown by remember(payloadId, isFullScreen) { mutableStateOf(false) }
    val placementHolder = remember(payloadId) { PopupPlacementHolder() }

    val animatedDragY by animateFloatAsState(
        targetValue = dragOffsetY,
        animationSpec = if (isDraggingDown || reduceMotion) RitalTokens.spatialSpec(true) else RitalTokens.spatialSpec(false),
        label = "popupDragY",
    )

    LaunchedEffect(closing, payloadId) {
        if (closing) {
            if (anchor != null) {
                FloatingBubbleService.requestPrepareMorphReturn()
            }
            if (reduceMotion) {
                delay(95L)
            } else {
                progress.animateTo(0f, tween((motionSeconds * 220).toInt(), easing = LinearEasing))
            }
            onDismiss()
        } else if (!reduceMotion) {
            // Skip the heavy first composition, so the opening is seen from its first frame.
            withFrameNanos { }
            progress.animateTo(1f, tween((motionSeconds * 560).toInt(), easing = LinearEasing))
        }
    }

    val placeAnchor = anchor.takeUnless { isFullScreen }
    // Only a popup beside the icon grows out of it.
    val sideAnchor = placeAnchor?.takeUnless { it.underTarget }
    val canSwipeDown = sideAnchor == null && !isFullScreen
    val dismissThresholdPx = with(density) { 88.dp.toPx() }
    val clampedBack = backProgress.coerceIn(0f, 1f)
    val scrimAlpha = (if (isFullScreen) 0.36f else 0.18f) * progress.value * (1f - clampedBack * 0.6f)

    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        // Sibling scrim sits behind the popup so taps inside never compete with SelectionContainer.
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black.copy(alpha = if (menu != null) 0f else scrimAlpha))
                .pointerInput(onDismiss, reduceMotion, anchor) {
                    detectTapGestures {
                        if (reduceMotion) {
                            if (anchor != null) FloatingBubbleService.requestPrepareMorphReturn()
                            onDismiss()
                        } else {
                            dismissRequested = true
                        }
                    }
                },
        )

        val cap = if (isFullScreen) Int.MAX_VALUE else with(density) { RitalTokens.PopupMaxWidth.roundToPx() }
        val availableWidth = with(density) {
            PopupPlacement.maxWidth(
                popupBounds(insets, direction, constraints.maxWidth, constraints.maxHeight),
                placeAnchor,
                cap,
            ).toDp()
        }

            Layout(
                content = {
                    val dragModifier = if (canSwipeDown) {
                        Modifier.draggable(
                            orientation = Orientation.Vertical,
                            state = rememberDraggableState { delta ->
                                isDraggingDown = true
                                val next = dragOffsetY + delta
                                dragOffsetY = next.coerceAtLeast(0f)
                            },
                            onDragStopped = { velocity ->
                                isDraggingDown = false
                                if (dragOffsetY > dismissThresholdPx || velocity > 900f) {
                                    RitalTokens.hapticTick(view)
                                    if (onSwipeDismiss != null) {
                                        onSwipeDismiss()
                                    } else {
                                        dismissRequested = true
                                    }
                                } else {
                                    dragOffsetY = 0f
                                }
                            },
                        )
                    } else {
                        Modifier
                    }

                    RitalPopup(
                        animateSize = false,
                        menu = menu,
                        modifier = Modifier
                            .then(dragModifier)
                            .graphicsLayer {
                                val t = progress.value
                                val dragFade = if (canSwipeDown) {
                                    (1f - animatedDragY / (dismissThresholdPx * 3.2f)).coerceIn(0.45f, 1f)
                                } else {
                                    1f
                                }
                                if (reduceMotion) {
                                    alpha = 1f - clampedBack * 0.45f
                                } else {
                                    // Pops out with a soft overshoot, folds back quickly without one.
                                    val grown = if (closing) t else Springs.bounce(t)
                                    val from = if (closing) 0.86f else 0.72f
                                    val scale = (from + (1f - from) * grown) * (1f - 0.12f * clampedBack)
                                    scaleX = scale
                                    scaleY = scale
                                    alpha = (if (closing) t * t * (3f - 2f * t) else (t * 3f).coerceAtMost(1f)) * dragFade
                                    val away = 1f - grown
                                    val target = anchor?.takeIf { it.underTarget && !isFullScreen }
                                    if (sideAnchor != null) {
                                        // Out of the icon, from the edge it sits on.
                                        val edgeSign = if (sideAnchor.onRight) 1f else -1f
                                        translationX = (away * 18.dp.toPx() + clampedBack * 14.dp.toPx()) * edgeSign
                                        val originY = PopupPlacement.morphAnchorYFraction(
                                            bubbleCenterY = sideAnchor.yFraction * placementHolder.windowHeightPx,
                                            popupTopY = placementHolder.topPx,
                                            popupHeight = placementHolder.heightPx,
                                        )
                                        transformOrigin = TransformOrigin(if (sideAnchor.onRight) 1f else 0f, originY)
                                    } else {
                                        // Out of the paragraph it is about, or up from the bottom.
                                        val above = target != null && placementHolder.topPx < target.targetTop
                                        val down = target != null && !above
                                        translationY = away * 20.dp.toPx() * (if (down) -1f else 1f) +
                                            animatedDragY + clampedBack * 16.dp.toPx()
                                        transformOrigin = TransformOrigin(0.5f, if (down) 0f else 1f)
                                    }
                                }
                            },
                    ) { content(availableWidth) }
                },
            ) { measurables, outer ->
                val bounds = popupBounds(insets, direction, outer.maxWidth, outer.maxHeight)
                val maxWidth = PopupPlacement.maxWidth(bounds, placeAnchor, cap)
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
                    val (x, y) = PopupPlacement.place(bounds, placeAnchor, popup.width, popup.height)
                    placementHolder.windowHeightPx = outer.maxHeight.toFloat().coerceAtLeast(1f)
                    placementHolder.topPx = y.toFloat()
                    placementHolder.heightPx = popup.height.toFloat().coerceAtLeast(1f)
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
    val reduceMotion = LocalReduceMotion.current
    val view = LocalView.current
    var entered by remember { mutableStateOf(reduceMotion) }
    LaunchedEffect(Unit) { entered = true }
    val scale by animateFloatAsState(
        targetValue = if (entered || reduceMotion) 1f else 0.92f,
        animationSpec = RitalTokens.spatialSpec(reduceMotion),
        label = "dialogScale",
    )
    val alpha by animateFloatAsState(
        targetValue = if (entered || reduceMotion) 1f else 0f,
        animationSpec = RitalTokens.effectsSpec(reduceMotion),
        label = "dialogAlpha",
    )

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        Box(
            modifier = Modifier.fillMaxSize(),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .pointerInput(onDismiss) { detectTapGestures { onDismiss() } },
            )
            Box(
                modifier = Modifier
                    .windowInsetsPadding(WindowInsets.safeDrawing)
                    .padding(RitalTokens.SpaceL),
                contentAlignment = Alignment.Center,
            ) {
                RitalPopup(
                    modifier = Modifier
                        .widthIn(max = RitalTokens.PopupMaxWidth)
                        .fillMaxWidth()
                        .graphicsLayer {
                            this.alpha = alpha.coerceIn(0f, 1f)
                            scaleX = if (reduceMotion) 1f else scale
                            scaleY = if (reduceMotion) 1f else scale
                        },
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
                    Row(
                        modifier = Modifier.align(Alignment.End),
                        horizontalArrangement = Arrangement.spacedBy(RitalTokens.SpaceS),
                    ) {
                        TextButton(
                            onClick = {
                                RitalTokens.hapticTick(view)
                                onDismiss()
                            },
                            modifier = Modifier.defaultMinSize(minHeight = RitalTokens.TouchTarget),
                        ) {
                            Text(if (confirmLabel == null) l10n.close else l10n.cancel, color = colors.textSecondary)
                        }
                        if (confirmLabel != null) {
                            TextButton(
                                onClick = {
                                    RitalTokens.hapticConfirm(view)
                                    onConfirm()
                                },
                                modifier = Modifier.defaultMinSize(minHeight = RitalTokens.TouchTarget),
                            ) {
                                Text(confirmLabel, color = colors.accent)
                            }
                        }
                    }
                }
            }
        }
    }
}
