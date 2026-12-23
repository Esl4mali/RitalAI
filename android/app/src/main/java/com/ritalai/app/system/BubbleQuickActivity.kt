package com.ritalai.app.system

/**
 * Dedicated singleTask translucent activity for the floating bubble & quick tile popups,
 * separated from [ProcessTextActivity] so `ACTION_PROCESS_TEXT` uses `standard` launchMode
 * and properly delivers `setResult(RESULT_OK, EXTRA_PROCESS_TEXT)` back to calling apps.
 *
 * This activity is `exported="false"`; only it accepts internal captured-text extras.
 */
class BubbleQuickActivity : ProcessTextActivity() {
    override fun isInternalBubbleActivity(): Boolean = true
}
