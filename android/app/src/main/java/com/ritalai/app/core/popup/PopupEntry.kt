package com.ritalai.app.core.popup

enum class Relaunch { KEEP, CLOSE, RESTART }

/** What the popup does when it is opened, or opened again, and which text it may start with. */
object PopupEntry {
    /**
     * Once the popup has been out of sight, whatever it held belongs to an earlier moment, so it starts
     * afresh. A drop and a text sent from another app always do. A bubble tap on a visible popup closes it.
     */
    fun relaunch(wasVisible: Boolean, isDrop: Boolean, isBubbleTap: Boolean, hasText: Boolean): Relaunch = when {
        isDrop || !wasVisible -> Relaunch.RESTART
        isBubbleTap -> Relaunch.CLOSE
        hasText -> Relaunch.RESTART
        else -> Relaunch.KEEP
    }

    /** A selection is only offered while it is recent and its app is still the one in front. */
    fun usableSelection(
        text: String,
        selectedIn: String,
        foreground: String?,
        ageMs: Long,
        maxAgeMs: Long,
    ): String = if (ageMs in 0..maxAgeMs && selectedIn.isNotEmpty() && selectedIn == foreground) text else ""
}
