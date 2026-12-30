package com.ritalai.app.core

import com.ritalai.app.core.popup.PopupAnchor
import com.ritalai.app.core.popup.PopupBounds
import com.ritalai.app.core.popup.PopupPlacement
import com.ritalai.app.core.model.MenuItem
import com.ritalai.app.core.service.PlainText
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
        val old = listOf("translate", "improve", "understand", "reply", "ask")
        assertEquals(MenuItem.defaults, MenuItem.migrated(old))
        val chosen = MenuItem.defaults + "improve"
        assertEquals(chosen, MenuItem.migrated(chosen))
    }

    @Test
    fun mergedToolsMoveToTheOneThatHoldsThem() {
        assertEquals("improve", MenuItem.renamed("fix"))
        assertEquals("understand", MenuItem.renamed("summarize"))
    }

    @Test
    fun repliesWrittenWithLabelsNeverShowThem() {
        val replies = listOf(SmartReplies.Reply("موافقة", "تمام."), SmartReplies.Reply("اعتذار", "آسف."))
        listOf(
            "**Label:** موافقة\n**Reply:** تمام.\n\n**Label:** اعتذار\n**Reply:** آسف.",
            "1. **Label:** موافقة **Reply:** تمام.\n2. **Label:** اعتذار **Reply:** آسف.",
            "**موافقة:** تمام.\n\n**اعتذار:** آسف.",
            "{\"label\":\"موافقة\",\"reply\":\"@Ahmed، تمام.\"}\n{\"label\":\"اعتذار\",\"reply\":\"آسف.\"}",
        ).forEach { assertEquals(it, replies, SmartReplies.parse(it)) }
    }

    @Test
    fun markdownMarksAreDroppedButNotFromCodeOrMarkedText() {
        assertEquals("Title\n• One: a\n• two * 3", PlainText.of("## Title\n* **One:** a\n* two * 3"))
        assertEquals("```\n# x\n```", PlainText.of("```\n# x\n```"))
        assertEquals("**hi**", PlainText.of("**hi**", "**أهلا**"))
        assertEquals("an important word, وكلمة and both", PlainText.of("an *important* word, و*كلمة* and ***both***"))
        assertEquals("5*3*2 and 2 * 3 * 4 and *.txt", PlainText.of("5*3*2 and 2 * 3 * 4 and *.txt"))
        assertEquals("See the site (https://a.com/x_(y)).", PlainText.of("See [the site](https://a.com/x_(y))."))
    }
}
