package com.ritalai.app.ui.theme

import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.FastOutLinearInEasing
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp

/** True when the user turned animations off in the system settings. */
val LocalReduceMotion = staticCompositionLocalOf { false }

/** Shared radii, spacing, touch targets, haptics and M3-aligned spatial/effects motion tokens. */
object RitalTokens {
    val PopupShape = RoundedCornerShape(18.dp)
    val CardShape = RoundedCornerShape(16.dp)
    val TileShape = RoundedCornerShape(12.dp)

    val SpaceXs = 4.dp
    val SpaceS = 8.dp
    val SpaceM = 10.dp
    val SpaceL = 16.dp

    val PopupMaxWidth = 420.dp
    val ExpandedWidthBreakpoint = 600.dp
    val TwoPaneWidthBreakpoint = 840.dp
    val TouchTarget = 48.dp
    val IconSize = 18.dp

    const val STAGGER_MS = 32L

    /** Container transforms, bounds and layout shifts: crisp settle with zero wobble (~260ms). */
    fun <T> spatialSpec(reduceMotion: Boolean): FiniteAnimationSpec<T> =
        if (reduceMotion) snap() else spring(dampingRatio = 0.85f, stiffness = 480f)

    /** Chips, active pills, indicators and compact control reflow (~190ms). */
    fun <T> snappySpec(reduceMotion: Boolean): FiniteAnimationSpec<T> =
        if (reduceMotion) snap() else spring(dampingRatio = 0.82f, stiffness = 620f)

    /** Non-spatial opacity, color, tint and icon cross-morphs (never bouncy). */
    fun <T> effectsSpec(reduceMotion: Boolean): FiniteAnimationSpec<T> =
        tween(durationMillis = if (reduceMotion) 110 else 150, easing = FastOutSlowInEasing)

    /** Crisp dismissal/collapse curve. */
    fun <T> exitSpec(reduceMotion: Boolean): FiniteAnimationSpec<T> =
        tween(durationMillis = if (reduceMotion) 90 else 155, easing = FastOutLinearInEasing)

    /** Alias kept for existing callers; resolves to [spatialSpec]. */
    fun <T> motionSpec(reduceMotion: Boolean): FiniteAnimationSpec<T> =
        spatialSpec(reduceMotion)

    /** Growing, moving and entering: critically damped, instant when Reduce Motion is on. */
    @Composable
    @ReadOnlyComposable
    fun <T> motion(): FiniteAnimationSpec<T> = spatialSpec(LocalReduceMotion.current)

    /** Press feedback. */
    @Composable
    @ReadOnlyComposable
    fun <T> press(): FiniteAnimationSpec<T> =
        if (LocalReduceMotion.current) snap() else spring(dampingRatio = 0.72f, stiffness = 900f)

    fun reducedFadeEnter(): EnterTransition = fadeIn(tween(110))

    fun reducedFadeExit(): ExitTransition = fadeOut(tween(90))

    fun horizontalTabEnter(direction: Int, reduceMotion: Boolean): EnterTransition =
        if (reduceMotion) {
            reducedFadeEnter()
        } else {
            slideInHorizontally(
                initialOffsetX = { it / 14 * direction },
                animationSpec = spatialSpec<IntOffset>(reduceMotion),
            ) + fadeIn(effectsSpec<Float>(reduceMotion))
        }

    fun horizontalTabExit(direction: Int, reduceMotion: Boolean): ExitTransition =
        if (reduceMotion) {
            reducedFadeExit()
        } else {
            slideOutHorizontally(
                targetOffsetX = { -it / 16 * direction },
                animationSpec = spatialSpec<IntOffset>(reduceMotion),
            ) + fadeOut(exitSpec<Float>(reduceMotion))
        }

    @Composable
    @ReadOnlyComposable
    fun verticalBarEnter(): EnterTransition =
        if (LocalReduceMotion.current) {
            reducedFadeEnter()
        } else {
            slideInVertically(initialOffsetY = { it }, animationSpec = motion<IntOffset>()) +
                fadeIn(effectsSpec<Float>(false))
        }

    @Composable
    @ReadOnlyComposable
    fun verticalBarExit(): ExitTransition =
        if (LocalReduceMotion.current) {
            reducedFadeExit()
        } else {
            slideOutVertically(targetOffsetY = { it }, animationSpec = motion<IntOffset>()) +
                fadeOut(exitSpec<Float>(false))
        }

    fun hapticTick(view: View) {
        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
    }

    fun hapticConfirm(view: View) {
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            HapticFeedbackConstants.CONFIRM
        } else {
            HapticFeedbackConstants.KEYBOARD_TAP
        }
        view.performHapticFeedback(code)
    }

    fun hapticReject(view: View) {
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            HapticFeedbackConstants.REJECT
        } else {
            HapticFeedbackConstants.LONG_PRESS
        }
        view.performHapticFeedback(code)
    }

    fun hapticOpen(view: View) {
        view.performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK)
    }
}
