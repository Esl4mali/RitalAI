package com.ritalai.app.core.service

/** An answer without Markdown marks, which the cards would show as they are. */
object PlainText {
    private val BOLD = Regex("""(?<![A-Za-z0-9*])\*{2,3}(?=[^\s*])([^\n]*?[^\s*])\*{2,3}(?!\*)""")
    private val ITALIC = Regex("""(?<![A-Za-z\p{N}*])\*(?=[^\s*])([^\n*]*?[^\s*])\*(?![A-Za-z\p{N}*])""")
    private val LINK = Regex("""!?\[([^\]\n]+)\]\(((?:https?://|mailto:)[^\s()]*(?:\([^\s()]*\)[^\s()]*)*)(?:[ \t]+"[^"\n]*")?\)""")
    private val HEADING = Regex("""^[ \t]{0,3}#{1,6}[ \t]+""", RegexOption.MULTILINE)
    private val STAR_BULLET = Regex("""^([ \t]*)\*[ \t]+""", RegexOption.MULTILINE)

    /** Code, and an answer about a [source] that had marks itself, stay as they are. */
    fun of(answer: String, source: String = ""): String {
        val marked = listOf(BOLD, ITALIC, LINK, HEADING, STAR_BULLET).any { it.containsMatchIn(source) }
        if (marked || "```" in answer) return answer
        return answer.replace(HEADING, "").replace(STAR_BULLET, "$1• ").replace(BOLD, "$1")
            .replace(ITALIC, "$1").replace(LINK, "$1 ($2)")
    }
}
