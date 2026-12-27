package com.ritalai.app.ui.theme

import android.animation.ValueAnimator
import android.app.Activity
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.view.WindowCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.ritalai.app.core.model.AccentTheme
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.GlassStyle
import com.ritalai.app.data.RitalSettings
import kotlin.math.pow

@Immutable
data class RitalColors(
    val isDark: Boolean,
    val background: Color,
    val surface: Color,
    val surfaceElevated: Color,
    val cardBorder: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val accent: Color,
    val accentSecondary: Color,
    val onAccent: Color,
    val danger: Color = Color(0xFFEF4444),
    val success: Color = Color(0xFF10B981),
    val warning: Color = Color(0xFFF59E0B),
)

val LocalRitalColors = staticCompositionLocalOf {
    RitalColors(
        isDark = true,
        background = Color(0xFF000000),
        surface = Color(0xFF0B0F17),
        surfaceElevated = Color(0xFF131926),
        cardBorder = Color.White.copy(alpha = 0.09f),
        textPrimary = Color(0xFFF8FAFC),
        textSecondary = Color(0xFF94A3B8),
        accent = Color(0xFF22D3EE),
        accentSecondary = Color(0xFF7366F5),
        onAccent = Color(0xFF020617),
    )
}

private fun Color.relativeLuminance(): Float {
    fun channel(v: Float): Float =
        if (v <= 0.03928f) v / 12.92f else ((v + 0.055f) / 1.055f).pow(2.4f)
    return 0.2126f * channel(red) + 0.7152f * channel(green) + 0.0722f * channel(blue)
}

private fun contrastRatio(a: Color, b: Color): Float {
    val la = a.relativeLuminance()
    val lb = b.relativeLuminance()
    return (maxOf(la, lb) + 0.05f) / (minOf(la, lb) + 0.05f)
}

/** Clamps custom or light-mode accent luminance so text/icons stay >= 4.5:1 against surfaces. */
private fun accessibleAccent(raw: Color, isDark: Boolean, targetSurface: Color): Color {
    if (contrastRatio(raw, targetSurface) >= 4.5f) return raw
    val targetPole = if (isDark) Color.White else Color(0xFF020617)
    var low = 0f
    var high = 1f
    var best = targetPole
    repeat(16) {
        val mid = (low + high) * 0.5f
        val candidate = lerp(raw, targetPole, mid)
        if (contrastRatio(candidate, targetSurface) >= 4.5f) {
            best = candidate
            high = mid
        } else {
            low = mid
        }
    }
    return best
}

@Composable
fun RitalTheme(
    settings: RitalSettings,
    isTranslucentPopup: Boolean = false,
    content: @Composable () -> Unit,
) {
    val isDark = when (settings.appearanceMode) {
        AppearanceMode.DARK -> true
        AppearanceMode.LIGHT -> false
        AppearanceMode.SYSTEM -> isSystemInDarkTheme()
    }

    val lifecycleOwner = LocalLifecycleOwner.current
    var reduceMotion by remember { mutableStateOf(!ValueAnimator.areAnimatorsEnabled()) }
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                reduceMotion = !ValueAnimator.areAnimatorsEnabled()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    val bg = if (isDark) Color(0xFF000000) else Color(0xFFF3F6FB)
    val baseSurface = if (isDark) Color(0xFF0E1420) else Color(0xFFFFFFFF)
    val baseElevated = if (isDark) Color(0xFF161E2E) else Color(0xFFEEF2F8)

    val rgb = settings.effectiveAccentRGB()
    val rawAccent = Color(rgb.r.coerceIn(0f, 1f), rgb.g.coerceIn(0f, 1f), rgb.b.coerceIn(0f, 1f))
    val baseAccent = when {
        settings.accentTheme == AccentTheme.PURE_BLACK && isDark -> Color(0xFFCBD5E1)
        settings.accentTheme == AccentTheme.PURE_WHITE && !isDark -> Color(0xFF0F172A)
        settings.accentTheme == AccentTheme.PURE_WHITE && isDark -> Color(0xFFF8FAFC)
        else -> accessibleAccent(rawAccent, isDark = isDark, targetSurface = baseElevated)
    }
    val secRgb = settings.accentTheme.secondaryRGB
    val rawSecondary = if (settings.accentTheme == AccentTheme.CUSTOM) {
        baseAccent
    } else {
        accessibleAccent(Color(secRgb.r, secRgb.g, secRgb.b), isDark = isDark, targetSurface = baseElevated)
    }
    val darkOnAccent = Color(0xFF020617)
    val onAccent = if (contrastRatio(darkOnAccent, baseAccent) >= contrastRatio(Color.White, baseAccent)) {
        darkOnAccent
    } else {
        Color.White
    }

    val dangerColor = if (isDark) Color(0xFFEF4444) else Color(0xFFC62828)
    val successColor = if (isDark) Color(0xFF10B981) else Color(0xFF047857)
    val warningColor = if (isDark) Color(0xFFF59E0B) else Color(0xFFB45309)

    val glassAlpha = when (settings.glassStyle) {
        GlassStyle.LIQUID_GLASS -> if (isDark) 0.78f else 0.86f
        GlassStyle.GLASS -> if (isDark) 0.86f else 0.90f
        GlassStyle.TRANSLUCENT -> if (isDark) 0.68f else 0.78f
        GlassStyle.SOLID -> 1.0f
    }

    val border = if (isDark) {
        Color.White.copy(alpha = if (settings.glassStyle == GlassStyle.LIQUID_GLASS) 0.13f else 0.08f)
    } else {
        Color(0xFF0F172A).copy(alpha = 0.12f)
    }

    val animSpec: FiniteAnimationSpec<Color> = if (reduceMotion) {
        snap()
    } else {
        spring(dampingRatio = 0.9f, stiffness = Spring.StiffnessMediumLow)
    }
    val animBg by animateColorAsState(bg, animSpec, label = "themeBg")
    val animSurface by animateColorAsState(baseSurface.copy(alpha = glassAlpha), animSpec, label = "themeSurface")
    val animElevated by animateColorAsState(baseElevated.copy(alpha = minOf(1f, glassAlpha + 0.06f)), animSpec, label = "themeElevated")
    val animAccent by animateColorAsState(baseAccent, animSpec, label = "themeAccent")
    val animAccentSec by animateColorAsState(rawSecondary, animSpec, label = "themeAccentSec")
    val animTextPrimary by animateColorAsState(if (isDark) Color(0xFFF8FAFC) else Color(0xFF0F172A), animSpec, label = "themeTextPrimary")
    val animTextSecondary by animateColorAsState(if (isDark) Color(0xFF94A3B8) else Color(0xFF475569), animSpec, label = "themeTextSecondary")

    val ritalColors = RitalColors(
        isDark = isDark,
        background = animBg,
        surface = animSurface,
        surfaceElevated = animElevated,
        cardBorder = border,
        textPrimary = animTextPrimary,
        textSecondary = animTextSecondary,
        accent = animAccent,
        accentSecondary = animAccentSec,
        onAccent = onAccent,
        danger = dangerColor,
        success = successColor,
        warning = warningColor,
    )

    val m3Scheme = if (isDark) {
        darkColorScheme(
            primary = baseAccent,
            onPrimary = onAccent,
            secondary = rawSecondary,
            background = bg,
            surface = baseSurface,
            surfaceVariant = baseElevated,
            onBackground = ritalColors.textPrimary,
            onSurface = ritalColors.textPrimary,
            onSurfaceVariant = ritalColors.textSecondary,
            outline = border,
            error = dangerColor,
        )
    } else {
        lightColorScheme(
            primary = baseAccent,
            onPrimary = onAccent,
            secondary = rawSecondary,
            background = bg,
            surface = baseSurface,
            surfaceVariant = baseElevated,
            onBackground = ritalColors.textPrimary,
            onSurface = ritalColors.textPrimary,
            onSurfaceVariant = ritalColors.textSecondary,
            outline = border,
            error = dangerColor,
        )
    }

    val direction = if (settings.uiLanguage == AppLanguage.ARABIC) LayoutDirection.Rtl else LayoutDirection.Ltr
    val view = LocalView.current
    if (!view.isInEditMode && !isTranslucentPopup) {
        LaunchedEffect(isDark, view) {
            val activity = view.context as? Activity ?: return@LaunchedEffect
            val window = activity.window ?: return@LaunchedEffect
            val controller = WindowCompat.getInsetsController(window, view)
            controller.isAppearanceLightStatusBars = !isDark
            controller.isAppearanceLightNavigationBars = !isDark
        }
    }

    CompositionLocalProvider(
        LocalRitalColors provides ritalColors,
        LocalLayoutDirection provides direction,
        LocalReduceMotion provides reduceMotion,
    ) {
        MaterialTheme(
            colorScheme = m3Scheme,
            content = content,
        )
    }
}
