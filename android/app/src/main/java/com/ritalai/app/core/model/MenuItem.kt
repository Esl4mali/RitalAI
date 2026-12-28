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
        val defaults: List<MenuItem> = listOf(TRANSLATE, IMPROVE, UNDERSTAND, REPLY, ASK)

        fun fromRaw(raw: String?): MenuItem? = entries.firstOrNull { it.rawValue == raw }
    }
}
