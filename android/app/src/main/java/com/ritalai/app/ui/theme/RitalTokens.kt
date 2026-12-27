package com.ritalai.app.ui.theme

import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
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

/** The only place for the popup's radii, spacing, sizes and motion. */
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
    val TouchTarget = 48.dp
    val IconSize = 18.dp

    const val STAGGER_MS = 32L

    fun <T> motionSpec(reduceMotion: Boolean): FiniteAnimationSpec<T> =
        if (reduceMotion) snap() else spring(dampingRatio = 0.86f, stiffness = 420f)

    /** Growing, moving and entering: critically damped, instant when Reduce Motion is on. */
    @Composable
    @ReadOnlyComposable
    fun <T> motion(): FiniteAnimationSpec<T> = motionSpec(LocalReduceMotion.current)

    /** Press feedback. */
    @Composable
    @ReadOnlyComposable
    fun <T> press(): FiniteAnimationSpec<T> =
        if (LocalReduceMotion.current) snap() else spring(dampingRatio = 0.72f, stiffness = 900f)

    fun horizontalTabEnter(direction: Int, reduceMotion: Boolean): EnterTransition =
        if (reduceMotion) {
            fadeIn(tween(0))
        } else {
            slideInHorizontally(
                initialOffsetX = { it / 14 * direction },
                animationSpec = motionSpec<IntOffset>(reduceMotion),
            ) + fadeIn(motionSpec<Float>(reduceMotion))
        }

    fun horizontalTabExit(direction: Int, reduceMotion: Boolean): ExitTransition =
        if (reduceMotion) {
            fadeOut(tween(0))
        } else {
            slideOutHorizontally(
                targetOffsetX = { -it / 16 * direction },
                animationSpec = motionSpec<IntOffset>(reduceMotion),
            ) + fadeOut(motionSpec<Float>(reduceMotion))
        }

    @Composable
    @ReadOnlyComposable
    fun verticalBarEnter(): EnterTransition =
        if (LocalReduceMotion.current) {
            fadeIn(tween(0))
        } else {
            slideInVertically(initialOffsetY = { it }, animationSpec = motion<IntOffset>()) + fadeIn(motion<Float>())
        }

    @Composable
    @ReadOnlyComposable
    fun verticalBarExit(): ExitTransition =
        if (LocalReduceMotion.current) {
            fadeOut(tween(0))
        } else {
            slideOutVertically(targetOffsetY = { it }, animationSpec = motion<IntOffset>()) + fadeOut(motion<Float>())
        }
}
