package com.ritalai.app.core.service

/** An answer without Markdown marks, which the cards would show as they are. */
object PlainText {
    private val BOLD = Regex("""(?<![A-Za-z0-9*])\*\*(?=[^\s*])([^\n]*?[^\s*])\*\*(?!\*)""")
    private val HEADING = Regex("""^[ \t]{0,3}#{1,6}[ \t]+""", RegexOption.MULTILINE)
    private val STAR_BULLET = Regex("""^([ \t]*)\*[ \t]+""", RegexOption.MULTILINE)

    /** Code, and an answer about a [source] that had marks itself, stay as they are. */
    fun of(answer: String, source: String = ""): String {
        val marked = listOf(BOLD, HEADING, STAR_BULLET).any { it.containsMatchIn(source) }
        if (marked || "```" in answer) return answer
        return answer.replace(HEADING, "").replace(STAR_BULLET, "$1• ").replace(BOLD, "$1")
    }
}
