package com.ritalai.app.ui.theme

import android.animation.ValueAnimator
import android.app.Activity
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.view.WindowCompat
import com.ritalai.app.core.model.AccentTheme
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.GlassStyle
import com.ritalai.app.data.RitalSettings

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

@Composable
fun RitalTheme(
    settings: RitalSettings,
    content: @Composable () -> Unit,
) {
    val isDark = when (settings.appearanceMode) {
        AppearanceMode.DARK -> true
        AppearanceMode.LIGHT -> false
        AppearanceMode.SYSTEM -> isSystemInDarkTheme()
    }

    val rgb = settings.effectiveAccentRGB()
    val rawAccent = Color(rgb.r, rgb.g, rgb.b)
    val accent = when {
        settings.accentTheme == AccentTheme.PURE_BLACK && isDark -> Color(0xFFCBD5E1)
        settings.accentTheme == AccentTheme.PURE_WHITE && !isDark -> Color(0xFF0F172A)
        else -> rawAccent
    }
    val secRgb = settings.accentTheme.secondaryRGB
    val accentSecondary = if (settings.accentTheme == AccentTheme.CUSTOM) accent else Color(secRgb.r, secRgb.g, secRgb.b)
    val lum = 0.299f * accent.red + 0.587f * accent.green + 0.114f * accent.blue
    val onAccent = if (lum > 0.55f) Color(0xFF020617) else Color.White

    val glassAlpha = when (settings.glassStyle) {
        GlassStyle.LIQUID_GLASS -> if (isDark) 0.78f else 0.86f
        GlassStyle.GLASS -> if (isDark) 0.86f else 0.90f
        GlassStyle.TRANSLUCENT -> if (isDark) 0.68f else 0.78f
        GlassStyle.SOLID -> 1.0f
    }

    val bg = if (isDark) Color(0xFF000000) else Color(0xFFF3F6FB)
    val baseSurface = if (isDark) Color(0xFF0E1420) else Color(0xFFFFFFFF)
    val baseElevated = if (isDark) Color(0xFF161E2E) else Color(0xFFEEF2F8)
    val border = if (isDark) {
        Color.White.copy(alpha = if (settings.glassStyle == GlassStyle.LIQUID_GLASS) 0.13f else 0.08f)
    } else {
        Color(0xFF0F172A).copy(alpha = 0.09f)
    }

    val animSpec = spring<Color>(dampingRatio = 0.9f, stiffness = Spring.StiffnessMediumLow)
    val animBg by animateColorAsState(bg, animSpec, label = "themeBg")
    val animSurface by animateColorAsState(baseSurface.copy(alpha = glassAlpha), animSpec, label = "themeSurface")
    val animElevated by animateColorAsState(baseElevated.copy(alpha = minOf(1f, glassAlpha + 0.06f)), animSpec, label = "themeElevated")
    val animAccent by animateColorAsState(accent, animSpec, label = "themeAccent")
    val animAccentSec by animateColorAsState(accentSecondary, animSpec, label = "themeAccentSec")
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
    )

    val m3Scheme = if (isDark) {
        darkColorScheme(
            primary = accent,
            onPrimary = onAccent,
            secondary = accentSecondary,
            background = bg,
            surface = baseSurface,
            surfaceVariant = baseElevated,
            onBackground = ritalColors.textPrimary,
            onSurface = ritalColors.textPrimary,
            onSurfaceVariant = ritalColors.textSecondary,
            outline = border,
        )
    } else {
        lightColorScheme(
            primary = accent,
            onPrimary = onAccent,
            secondary = accentSecondary,
            background = bg,
            surface = baseSurface,
            surfaceVariant = baseElevated,
            onBackground = ritalColors.textPrimary,
            onSurface = ritalColors.textPrimary,
            onSurfaceVariant = ritalColors.textSecondary,
            outline = border,
        )
    }

    val reduceMotion = remember { !ValueAnimator.areAnimatorsEnabled() }
    val direction = if (settings.uiLanguage == AppLanguage.ARABIC) LayoutDirection.Rtl else LayoutDirection.Ltr
    val view = LocalView.current
    if (!view.isInEditMode) {
        SideEffect {
            val activity = view.context as? Activity ?: return@SideEffect
            val window = activity.window ?: return@SideEffect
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
