package com.ritalai.app.core.model

data class RGBColor(val r: Float, val g: Float, val b: Float)

enum class AppearanceMode(val rawValue: String) {
    SYSTEM("system"),
    DARK("dark"),
    LIGHT("light");

    companion object {
        fun fromRaw(raw: String?): AppearanceMode = entries.firstOrNull { it.rawValue == raw } ?: DARK
    }
}

enum class GlassStyle(val rawValue: String) {
    LIQUID_GLASS("liquidGlass"),
    GLASS("glass"),
    TRANSLUCENT("translucent"),
    SOLID("solid");

    companion object {
        fun fromRaw(raw: String?): GlassStyle = entries.firstOrNull { it.rawValue == raw } ?: LIQUID_GLASS
    }
}

enum class AccentTheme(
    val rawValue: String,
    val primaryRGB: RGBColor,
    val secondaryRGB: RGBColor,
) {
    AURA("aura", RGBColor(0.13f, 0.83f, 0.93f), RGBColor(0.45f, 0.40f, 0.96f)),
    OCEAN("ocean", RGBColor(0.23f, 0.51f, 0.96f), RGBColor(0.05f, 0.65f, 0.91f)),
    EMERALD("emerald", RGBColor(0.06f, 0.73f, 0.51f), RGBColor(0.08f, 0.72f, 0.65f)),
    SUNSET("sunset", RGBColor(0.98f, 0.45f, 0.09f), RGBColor(0.93f, 0.28f, 0.60f)),
    ROYAL("royal", RGBColor(0.55f, 0.36f, 0.96f), RGBColor(0.85f, 0.27f, 0.94f)),
    GRAPHITE("graphite", RGBColor(0.58f, 0.64f, 0.72f), RGBColor(0.39f, 0.45f, 0.55f)),
    PURE_WHITE("pureWhite", RGBColor(0.96f, 0.97f, 0.99f), RGBColor(0.80f, 0.84f, 0.90f)),
    PURE_BLACK("pureBlack", RGBColor(0.12f, 0.14f, 0.18f), RGBColor(0.24f, 0.28f, 0.35f)),
    CUSTOM("custom", RGBColor(0.13f, 0.83f, 0.93f), RGBColor(0.45f, 0.40f, 0.96f));

    companion object {
        fun fromRaw(raw: String?): AccentTheme = entries.firstOrNull { it.rawValue == raw } ?: AURA
    }
}

enum class BubbleEdge(val rawValue: String) {
    LEFT("left"),
    RIGHT("right");

    companion object {
        fun fromRaw(raw: String?): BubbleEdge = entries.firstOrNull { it.rawValue == raw } ?: RIGHT
    }
}
