package com.ritalai.app.core

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.SmartLanguageOrder
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.popup.ActionUsage
import com.ritalai.app.core.popup.PopupAnchor
import com.ritalai.app.core.popup.PopupBounds
import com.ritalai.app.core.popup.PopupEntry
import com.ritalai.app.core.popup.PopupPanel
import com.ritalai.app.core.popup.PopupPlacement
import com.ritalai.app.core.popup.PopupResult
import com.ritalai.app.core.popup.PopupState
import com.ritalai.app.core.popup.RankContext
import com.ritalai.app.core.popup.Relaunch
import com.ritalai.app.core.popup.SmartAction
import com.ritalai.app.core.popup.SmartActionRanker
import com.ritalai.app.core.popup.shortList
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PopupCoreTest {
    private val services = WritingAction.customizableServices
    private val arabicLine = "أرسلت لك الملف صباح اليوم"
    private val englishLine = "I sent you the file this morning and it has the plan"

    private fun top(
        text: String,
        editable: Boolean = false,
        conversion: Boolean = false,
        enabled: List<WritingAction> = services,
        counts: Map<String, Int> = emptyMap(),
        ui: AppLanguage = AppLanguage.ARABIC,
    ): List<String> = SmartActionRanker.rank(RankContext(text, ui, enabled, editable, conversion, counts))
        .take(SmartActionRanker.VISIBLE_COUNT)
        .map { it.id }

    // Ranking
    @Test
    fun foreignTextPutsTranslateFirst() {
        assertEquals(listOf("translate", "summarize", "explain"), top(englishLine))
        assertEquals("translate", top(arabicLine, ui = AppLanguage.ENGLISH).first())
        assertEquals("translate", top("این گزارش را بخوانید").first())
    }

    @Test
    fun editableTextPutsFixingFirst() {
        assertEquals(listOf("fixGrammar", "rewrite", "translate"), top(arabicLine, editable = true))
        assertEquals("translate", top(englishLine, editable = true).first())
    }

    @Test
    fun longTextPutsSummaryFirst() {
        assertEquals("summarize", top(arabicLine.plus(" ").repeat(10)).first())
    }

    @Test
    fun conversionComesBeforeEverything() {
        assertEquals("convert", top("#FF8800", editable = true, conversion = true).first())
        assertEquals("convert", top("250 USD", conversion = true, counts = mapOf("explain" to 40)).first())
    }

    @Test
    fun plainTextFollowsTheUsersOrder() {
        val order = listOf(WritingAction.EXPLAIN, WritingAction.TONE, WritingAction.REWRITE, WritingAction.TRANSLATE)
        assertEquals(listOf("explain", "tone", "rewrite"), top(arabicLine, enabled = order))
    }

    @Test
    fun disabledToolsNeverAppear() {
        val enabled = services - WritingAction.TRANSLATE
        val ranked = SmartActionRanker.rank(RankContext(englishLine, AppLanguage.ARABIC, enabled))
        assertFalse(ranked.contains(SmartAction.Write(WritingAction.TRANSLATE)))
        assertEquals(enabled.size, ranked.size)
    }

    @Test
    fun everyEnabledToolAppearsOnce() {
        val ranked = SmartActionRanker.rank(RankContext(englishLine, AppLanguage.ARABIC, services, isEditable = true))
        assertEquals(services.size, ranked.size)
        assertEquals(services.size, ranked.distinct().size)
    }

    @Test
    fun habitsLiftAToolButNeverPastAStrongSignal() {
        val counts = mapOf(WritingAction.TONE.rawValue to 40)
        assertFalse("tone" in top(arabicLine))
        assertEquals(listOf("translate", "tone", "fixGrammar"), top(arabicLine, counts = counts))
        assertEquals("translate", top(englishLine, counts = counts).first())
        assertEquals(
            listOf("fixGrammar", "rewrite", "translate"),
            top(arabicLine, editable = true, counts = counts),
        )
    }

    @Test
    fun textWithoutLettersIsNotForeign() {
        assertFalse(SmartActionRanker.isForeign("12:30 !", AppLanguage.ARABIC))
        assertFalse(SmartActionRanker.isForeign("", AppLanguage.ENGLISH))
    }

    @Test
    fun useCountsStayBounded() {
        var counts = mapOf("explain" to 1)
        repeat(500) { counts = ActionUsage.record(counts, "translate") }
        assertTrue(counts.getValue("translate") <= 40)
        assertNull(counts["explain"])
    }

    // Stages
    @Test
    fun backStepsThroughEveryStageAndThenCloses() {
        val result = PopupState().open(PopupPanel.LANGUAGES).toggleExpanded().showResult()
        assertFalse(result.isExpanded)
        val withTools = result.toggleTools()
        val fullScreen = withTools.toggleFullScreen()

        assertEquals(withTools, fullScreen.back())
        assertEquals(result, withTools.back())
        val languages = result.back()!!
        assertEquals(PopupState(panel = PopupPanel.LANGUAGES), languages)
        assertEquals(PopupState(), languages.back())
        assertNull(PopupState().back())
        assertEquals(PopupState(), PopupState().toggleExpanded().back())
    }

    @Test
    fun enginesLeadBackToLanguagesAndKeepTheResult() {
        val engines = PopupState().open(PopupPanel.LANGUAGES).showResult().open(PopupPanel.ENGINES)
        assertEquals(PopupPanel.LANGUAGES, engines.back()?.panel)
        assertEquals(PopupResult.TEXT, engines.back()?.result)
        assertEquals(PopupPanel.LANGUAGES, engines.leavePanel().panel)
        assertEquals(PopupPanel.ACTIONS, engines.leavePanel().leavePanel().panel)
    }

    @Test
    fun askingReturnsToTheQuestionThenToTheStart() {
        val answered = PopupState(hasInput = true).ask().showResult()
        assertFalse(answered.showsInput)
        val question = answered.back()!!
        assertTrue(question.showsInput && question.isAsking)
        val start = question.back()!!
        assertFalse(start.isAsking)
        assertNull(start.back())
    }

    @Test
    fun shortListKeepsTheSelectedOptionVisible() {
        val all = listOf("a", "b", "c", "d")
        assertEquals(listOf("a", "b", "c"), shortList(all, null))
        assertEquals(listOf("a", "b", "c"), shortList(all, "b"))
        assertEquals(listOf("a", "b", "d"), shortList(all, "d"))
        assertEquals(listOf("a", "b", "c"), shortList(all, "x"))
        assertEquals(listOf("a"), shortList(listOf("a"), "a"))
    }

    @Test
    fun editingShowsTheInputUntilBackOrAResult() {
        val captured = PopupState()
        assertFalse(captured.showsInput)
        val editing = captured.showResult().edit()
        assertTrue(editing.showsInput)
        assertEquals(PopupResult.TEXT, editing.back()?.result)
        assertFalse(editing.back()!!.showsInput)
        assertFalse(editing.showResult().showsInput)
    }

    @Test
    fun askingAboutTheTextStepsBackToTheActions() {
        val answered = PopupState().toggleExpanded().open(PopupPanel.ASK).showResult()
        assertEquals(PopupPanel.ASK, answered.back()?.panel)
        assertEquals(PopupState(), answered.back()?.back())
    }

    // Opening
    @Test
    fun onlyAVisiblePopupKeepsOrClosesItsState() {
        fun decide(visible: Boolean, drop: Boolean = false, bubble: Boolean = false, text: Boolean = false) =
            PopupEntry.relaunch(wasVisible = visible, isDrop = drop, isBubbleTap = bubble, hasText = text)
        assertEquals(Relaunch.CLOSE, decide(visible = true, bubble = true))
        assertEquals(Relaunch.CLOSE, decide(visible = true, bubble = true, text = true))
        assertEquals(Relaunch.KEEP, decide(visible = true))
        assertEquals(Relaunch.RESTART, decide(visible = true, text = true))
        assertEquals(Relaunch.RESTART, decide(visible = true, drop = true, bubble = true))
        assertEquals(Relaunch.RESTART, decide(visible = false, bubble = true))
        assertEquals(Relaunch.RESTART, decide(visible = false))
    }

    @Test
    fun selectionsAreOfferedOnlyInTheirOwnApp() {
        fun offered(foreground: String?, age: Long = 1_000) =
            PopupEntry.usableSelection("secret", "app.a", foreground, age, maxAgeMs = 45_000)
        assertEquals("secret", offered("app.a"))
        assertEquals("", offered("app.b"))
        assertEquals("", offered(null))
        assertEquals("", offered("app.a", age = 45_001))
    }

    @Test
    fun onlyMeaningfulSelectionsAreOffered() {
        for (text in listOf("hello", "AI", "  مرحبا  ", "في", "Hello world", "أرسلت لك الملف صباح اليوم", "H2O", "日本語")) {
            assertTrue("expected meaningful: $text", PopupEntry.isMeaningfulSelection(text))
        }
        for (text in listOf("", "   ", "a", "A", "أ", "7", "42", "3.14", "1,000", "-50%", "a1", "...", "؟!", "😀😀")) {
            assertFalse("expected rejected: $text", PopupEntry.isMeaningfulSelection(text))
        }
        assertTrue(PopupEntry.isMeaningfulSelection("a".repeat(4000)))
        assertFalse(PopupEntry.isMeaningfulSelection("a".repeat(4001)))
        assertEquals("", PopupEntry.usableSelection("7", "app.a", "app.a", 1_000, maxAgeMs = 45_000))
        assertEquals("", PopupEntry.usableSelection("a", "app.a", "app.a", 1_000, maxAgeMs = 45_000))
    }

    // Placement
    private val screen = PopupBounds(
        width = 1000, height = 2000, left = 0, top = 100, right = 0, bottom = 100, margin = 20, bubbleReach = 150,
    )

    @Test
    fun popupSitsBesideTheBubble() {
        assertEquals(850 - 600 to 800, PopupPlacement.place(screen, PopupAnchor(onRight = true, yFraction = 0.4f), 600, 200))
        assertEquals(150 to 800, PopupPlacement.place(screen, PopupAnchor(onRight = false, yFraction = 0.4f), 600, 200))
        assertEquals(830, PopupPlacement.maxWidth(screen, PopupAnchor(onRight = true, yFraction = 0.4f), 5000))
        assertEquals(420, PopupPlacement.maxWidth(screen, PopupAnchor(onRight = true, yFraction = 0.4f), 420))
    }

    @Test
    fun popupStaysInsideTheSafeArea() {
        val low = PopupAnchor(onRight = true, yFraction = 0.95f)
        assertEquals(2000 - 100 - 20 - 700, PopupPlacement.place(screen, low, 600, 700).second)
        val high = PopupAnchor(onRight = true, yFraction = 0f)
        assertEquals(120, PopupPlacement.place(screen, high, 600, 200).second)
        // Taller than the space above the keyboard: the top stays visible.
        val keyboard = screen.copy(bottom = 1500)
        assertEquals(120, PopupPlacement.place(keyboard, low, 600, 700).second)
    }

    @Test
    fun withoutABubbleThePopupIsAtTheBottomCentre() {
        assertEquals(200 to 1680, PopupPlacement.place(screen, null, 600, 200))
        assertEquals(960, PopupPlacement.maxWidth(screen, null, 5000))
    }

    // Languages
    private fun targets(text: String, default: TranslationLanguage = TranslationLanguage.AUTO) =
        SmartLanguageOrder.targetsFor(
            text, default, AppLanguage.ARABIC, listOf(TranslationLanguage.TURKISH), TranslationLanguage.defaultPinned,
        )

    @Test
    fun targetsStartWithTheOppositeLanguageAndEndWithTheSource() {
        val forArabic = targets(arabicLine)
        assertEquals(listOf(TranslationLanguage.ENGLISH, TranslationLanguage.TURKISH), forArabic.take(2))
        assertEquals(TranslationLanguage.ARABIC, forArabic.last())
        assertEquals(TranslationLanguage.ARABIC, targets(englishLine).first())
        assertFalse(TranslationLanguage.AUTO in forArabic)
        assertEquals(TranslationLanguage.entries.size - 1, forArabic.distinct().size)
    }

    @Test
    fun theChosenDefaultLanguageComesFirstUnlessItIsTheSource() {
        assertEquals(TranslationLanguage.FRENCH, targets(englishLine, TranslationLanguage.FRENCH).first())
        assertEquals(TranslationLanguage.ENGLISH, targets(arabicLine, TranslationLanguage.ARABIC).first())
    }
}
