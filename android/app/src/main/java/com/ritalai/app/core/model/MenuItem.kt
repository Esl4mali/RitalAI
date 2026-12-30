package com.ritalai.app.core.model

/** A tile of the menu grid. "More" is always last and is not listed here. */
enum class MenuItem(val rawValue: String) {
    TRANSLATE("translate"),
    IMPROVE("improve"),
    UNDERSTAND("understand"),
    REPLY("reply"),
    ASK("ask"),
    SUMMARIZE("summarize"),
    FIX("fix");

    companion object {
        const val LIMIT = 5
        val defaults: List<MenuItem> = listOf(TRANSLATE, UNDERSTAND, REPLY, ASK)

        /** The default up to 2.0.2; a saved copy of it was never picked by the user. */
        private val oldDefaults = listOf(TRANSLATE, IMPROVE, UNDERSTAND, REPLY, ASK)

        fun migrated(saved: List<MenuItem>): List<MenuItem> = if (saved == oldDefaults) defaults else saved

        fun fromRaw(raw: String?): MenuItem? = entries.firstOrNull { it.rawValue == raw }
    }
}
