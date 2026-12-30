package com.ritalai.app.core.model

/** A built-in tool of the menu. The user's own prompts are tools too, under their own ids. */
enum class MenuItem(val rawValue: String, val choices: List<String> = emptyList()) {
    TRANSLATE("translate"),
    IMPROVE("improve", listOf("fixGrammar", "rewrite", "shorter", "expand", "tone")),
    UNDERSTAND("understand", listOf("explain", "summarize", "bullets")),
    REPLY("reply"),
    ASK("ask"),
    LOOKUP("lookup", listOf("dictionary", "wikipedia", "webSearch")),
    VISUAL("visual"),
    EDIT("edit"),
    FULL_PANEL("fullPanel");

    companion object {
        const val LIMIT = 5
        val defaults: List<String> = listOf(TRANSLATE, UNDERSTAND, REPLY, ASK).map { it.rawValue }

        /** The default up to 2.0.2; a saved copy of it was never picked by the user. */
        private val oldDefaults = listOf("translate", "improve", "understand", "reply", "ask")

        fun migrated(saved: List<String>): List<String> = if (saved == oldDefaults) defaults else saved

        /** Up to 2.1.0 these two were tools of their own; now each is a choice inside another. */
        fun renamed(raw: String): String = when (raw) {
            "summarize" -> UNDERSTAND.rawValue
            "fix" -> IMPROVE.rawValue
            else -> raw
        }

        fun fromRaw(raw: String?): MenuItem? = entries.firstOrNull { it.rawValue == raw }
    }
}
