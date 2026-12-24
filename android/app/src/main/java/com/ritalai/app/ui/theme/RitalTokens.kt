package com.ritalai.app.ui.theme

import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.unit.dp

/** True when the user turned animations off in the system settings. */
val LocalReduceMotion = staticCompositionLocalOf { false }

/** The only place for the popup's radii, spacing, sizes and motion. */
object RitalTokens {
    val PopupShape = RoundedCornerShape(18.dp)
    val CardShape = RoundedCornerShape(16.dp)
    val TileShape = RoundedCornerShape(12.dp)

    val SpaceXs = 4.dp
    val SpaceS = 6.dp
    val SpaceM = 10.dp
    val SpaceL = 16.dp

    val PopupMaxWidth = 420.dp
    val TouchTarget = 48.dp
    val IconSize = 18.dp

    const val STAGGER_MS = 32L

    /** Growing, moving and entering: quick, with a slight overshoot. */
    @Composable
    @ReadOnlyComposable
    fun <T> motion(): FiniteAnimationSpec<T> =
        if (LocalReduceMotion.current) snap() else spring(dampingRatio = 0.82f, stiffness = 420f)

    /** Press feedback. */
    @Composable
    @ReadOnlyComposable
    fun <T> press(): FiniteAnimationSpec<T> =
        if (LocalReduceMotion.current) snap() else spring(dampingRatio = 0.7f, stiffness = 900f)
}
