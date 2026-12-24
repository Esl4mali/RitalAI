package com.ritalai.app.core.popup

/** What the single row of the popup is offering. */
enum class PopupPanel { ACTIONS, LANGUAGES, TONES, ENGINES }

/** What is shown below the row. */
enum class PopupResult { NONE, TEXT, CONVERSION }

/**
 * Stages of the one popup, without any Android types. Text, output and errors live in the view model;
 * this only decides what is visible and where Back leads.
 */
data class PopupState(
    val panel: PopupPanel = PopupPanel.ACTIONS,
    /** "More" or "…" is open, so the row lists every option instead of the best three. */
    val isExpanded: Boolean = false,
    val result: PopupResult = PopupResult.NONE,
    /** The "…" under a result: engine, regenerate, speak, follow-up. */
    val showsTools: Boolean = false,
    val isFullScreen: Boolean = false,
    /** Opened without text, so the input row stays available for editing. */
    val hasInput: Boolean = false,
    /** The user tapped Ask and is writing a question. */
    val isAsking: Boolean = false,
) {
    val showsInput: Boolean
        get() = isFullScreen || (hasInput && result == PopupResult.NONE)

    fun toggleExpanded(): PopupState = copy(isExpanded = !isExpanded)

    fun toggleTools(): PopupState = copy(showsTools = !showsTools)

    fun toggleFullScreen(): PopupState = copy(isFullScreen = !isFullScreen)

    fun open(next: PopupPanel): PopupState =
        copy(panel = next, isExpanded = false, showsTools = false, isAsking = false)

    /** The Back tile in the row: other options, same result. Engines are reached from a translation. */
    fun leavePanel(): PopupState =
        open(if (panel == PopupPanel.ENGINES) PopupPanel.LANGUAGES else PopupPanel.ACTIONS)

    fun ask(): PopupState = copy(hasInput = true, isAsking = true, isExpanded = false)

    fun showResult(kind: PopupResult = PopupResult.TEXT): PopupState =
        copy(result = kind, isExpanded = false, showsTools = false)

    /** One stage back, or null when the popup should close. */
    fun back(): PopupState? = when {
        isFullScreen -> copy(isFullScreen = false)
        showsTools -> copy(showsTools = false)
        panel == PopupPanel.ENGINES -> leavePanel()
        isExpanded -> copy(isExpanded = false)
        result != PopupResult.NONE -> copy(result = PopupResult.NONE)
        isAsking -> copy(isAsking = false)
        panel != PopupPanel.ACTIONS -> leavePanel()
        else -> null
    }
}

/** The best three options, always keeping the [selected] one in sight. */
fun <T> shortList(all: List<T>, selected: T?): List<T> {
    val best = all.take(SmartActionRanker.VISIBLE_COUNT)
    return if (selected == null || selected in best || selected !in all) best else best.dropLast(1) + selected
}
