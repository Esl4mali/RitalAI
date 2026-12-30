package com.ritalai.app.core

import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.MenuItem
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.data.ToolPlace
import com.ritalai.app.data.isShown
import com.ritalai.app.data.placeOf
import com.ritalai.app.data.shownTools
import com.ritalai.app.data.toolIds
import com.ritalai.app.data.toolTitle
import com.ritalai.app.data.toolsIn
import com.ritalai.app.data.visibleChoices
import com.ritalai.app.data.withChoice
import com.ritalai.app.data.withPlace
import com.ritalai.app.data.withToolEdited
import com.ritalai.app.data.withToolMoved
import com.ritalai.app.data.withToolsReset
import com.ritalai.app.data.withoutTool
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MenuToolsTest {
    private val base = RitalSettings(customPrompts = listOf(CustomPrompt("p1", "Mine", "do")))

    @Test
    fun aToolGoesToTheMenuToMoreOrAwayAndTheMenuHasALimit() {
        assertEquals(listOf("improve", "lookup", "visual", "edit", "fullPanel", "p1"), base.toolsIn(ToolPlace.MORE))
        val full = base.withPlace("p1", ToolPlace.MENU)
        assertEquals(MenuItem.defaults + "p1", full.toolsIn(ToolPlace.MENU))
        assertEquals(full, full.withPlace("improve", ToolPlace.MENU))
        val hidden = full.withPlace("reply", ToolPlace.HIDDEN)
        assertEquals(setOf(WritingAction.SMART_REPLY), hidden.disabledServices)
        assertEquals(ToolPlace.MENU, hidden.withPlace("reply", ToolPlace.MENU).placeOf("reply"))
    }

    @Test
    fun movingSwapsWithTheNeighbourInTheSamePlace() {
        val moved = base.withToolMoved("lookup", -1)
        assertEquals(listOf("lookup", "improve"), moved.toolsIn(ToolPlace.MORE).take(2))
        assertEquals(MenuItem.defaults, moved.toolsIn(ToolPlace.MENU))
        assertEquals(WritingAction.customizableServices.toSet(), moved.serviceOrder.toSet())
        assertEquals(base, base.withToolMoved("translate", -1))
    }

    @Test
    fun choicesHideOneByOneButNeverTheLast() {
        val one = base.withChoice("understand", "summarize", false).withChoice("understand", "bullets", false)
        assertEquals(listOf("explain"), one.visibleChoices("understand"))
        assertEquals(one, one.withChoice("understand", "explain", false))
        val none = one.copy(disabledServices = setOf(WritingAction.EXPLAIN, WritingAction.SUMMARIZE))
        assertFalse("understand" in none.shownTools(ToolPlace.MENU))
        val hidden = base.withPlace("improve", ToolPlace.HIDDEN)
        assertFalse(hidden.isShown("rewrite"))
        assertTrue(hidden.isShown("explain"))
    }

    @Test
    fun namesAndInstructionsAreSavedAndResetAndOwnToolsStay() {
        val named = base.withToolEdited("reply", " Answer ", "be brief")
        assertEquals("Answer", named.toolTitle("reply", "Reply"))
        assertEquals("be brief", named.customServicePrompts["smartReply"])
        assertEquals("New", base.withToolEdited("p1", "New", "x").toolTitle("p1", ""))
        val reset = named.withToolsReset()
        assertEquals("Reply", reset.toolTitle("reply", "Reply"))
        assertTrue("p1" in reset.toolIds())
        assertFalse("p1" in reset.withoutTool("p1").toolIds())
    }
}
