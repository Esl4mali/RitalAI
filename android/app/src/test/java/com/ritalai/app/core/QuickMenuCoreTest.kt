package com.ritalai.app.core

import com.ritalai.app.core.popup.PopupAnchor
import com.ritalai.app.core.popup.PopupBounds
import com.ritalai.app.core.popup.PopupPlacement
import com.ritalai.app.core.service.SmartReplies
import org.junit.Assert.assertEquals
import org.junit.Test

class QuickMenuCoreTest {
    @Test
    fun smartRepliesAreReadFromAFencedAnswer() {
        val replies = SmartReplies.parse("```json\n[{\"label\":\"Accept\",\"reply\":\"Sure.\"},{\"label\":\"\",\"reply\":\"x\"}]\n```")
        assertEquals(listOf(SmartReplies.Reply("Accept", "Sure.")), replies)
        assertEquals(emptyList<SmartReplies.Reply>(), SmartReplies.parse("Sorry, I can't."))
    }

    @Test
    fun menuOpensUnderTheDroppedParagraphOrAboveWhenThereIsNoRoom() {
        val bounds = PopupBounds(width = 1000, height = 2000, margin = 10, bubbleReach = 200)
        val under = PopupAnchor(onRight = true, yFraction = 0.3f, targetTop = 300, targetBottom = 500)
        assertEquals(250 to 510, PopupPlacement.place(bounds, under, 500, 400))
        val low = under.copy(targetTop = 1700, targetBottom = 1900)
        assertEquals(250 to 1290, PopupPlacement.place(bounds, low, 500, 400))
    }

    @Test
    fun theOldDefaultMenuDropsImproveButAChoiceStays() {
        val old = listOf("translate", "improve", "understand", "reply", "ask").mapNotNull(com.ritalai.app.core.model.MenuItem::fromRaw)
        assertEquals(com.ritalai.app.core.model.MenuItem.defaults, com.ritalai.app.core.model.MenuItem.migrated(old))
        val chosen = com.ritalai.app.core.model.MenuItem.defaults + com.ritalai.app.core.model.MenuItem.IMPROVE
        assertEquals(chosen, com.ritalai.app.core.model.MenuItem.migrated(chosen))
    }
}
