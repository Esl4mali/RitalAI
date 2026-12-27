import CoreGraphics
import Testing
@testable import RitalAICore

@Suite("PopupCore")
struct PopupCoreTests {
    private let services = WritingAction.customizableServices
    private let arabicLine = "أرسلت لك الملف صباح اليوم"
    private let englishLine = "I sent you the file this morning and it has the plan"

    private func top(
        _ text: String,
        editable: Bool = false,
        conversion: Bool = false,
        enabled: [WritingAction] = WritingAction.customizableServices,
        counts: [String: Int] = [:],
        ui: AppLanguage = .arabic
    ) -> [String] {
        SmartActionRanker.rank(
            text: text, uiLanguage: ui, enabled: enabled,
            isEditable: editable, hasConversion: conversion, useCounts: counts
        )
        .prefix(SmartActionRanker.visibleCount)
        .map { $0.id }
    }

    @Test func foreignTextPutsTranslateFirst() {
        #expect(top(englishLine) == ["translate", "summarize", "explain"])
        #expect(top(arabicLine, ui: .english).first == "translate")
        #expect(top("این گزارش را بخوانید").first == "translate")
    }

    @Test func editableTextPutsFixingFirst() {
        #expect(top(arabicLine, editable: true) == ["fixGrammar", "rewrite", "translate"])
        #expect(top(englishLine, editable: true).first == "translate")
    }

    @Test func longTextPutsSummaryFirst() {
        #expect(top(String(repeating: arabicLine + " ", count: 10)).first == "summarize")
    }

    @Test func conversionComesBeforeEverything() {
        #expect(top("#FF8800", editable: true, conversion: true).first == "convert")
        #expect(top("250 USD", conversion: true, counts: ["explain": 40]).first == "convert")
    }

    @Test func plainTextFollowsTheUsersOrder() {
        let order: [WritingAction] = [.explain, .tone, .rewrite, .translate]
        #expect(top(arabicLine, enabled: order) == ["explain", "tone", "rewrite"])
    }

    @Test func disabledAndDuplicateToolsNeverAppear() {
        let enabled = services.filter { $0 != .translate }
        let ranked = SmartActionRanker.rank(text: englishLine, uiLanguage: .arabic, enabled: enabled)
        #expect(!ranked.contains(.write(.translate)))
        #expect(ranked.count == enabled.count)
        #expect(Set(ranked.map { $0.id }).count == enabled.count)
    }

    @Test func habitsLiftAToolButNeverPastAStrongSignal() {
        let counts = [WritingAction.tone.rawValue: 40]
        #expect(!top(arabicLine).contains("tone"))
        #expect(top(arabicLine, counts: counts) == ["translate", "tone", "fixGrammar"])
        #expect(top(englishLine, counts: counts).first == "translate")
        #expect(top(arabicLine, editable: true, counts: counts) == ["fixGrammar", "rewrite", "translate"])
    }

    @Test func textWithoutLettersIsNotForeign() {
        #expect(!SmartActionRanker.isForeign("12:30 !", uiLanguage: .arabic))
        #expect(!SmartActionRanker.isForeign("", uiLanguage: .english))
    }

    @Test func useCountsStayBounded() {
        var counts = ["explain": 1]
        for _ in 0..<500 { counts = ActionUsage.record(counts, id: "translate") }
        #expect((counts["translate"] ?? 0) <= 40)
        #expect(counts["explain"] == nil)
    }

    @Test func backStepsThroughEveryStageAndThenCloses() {
        let result = PopupState().opening(.languages).toggledExpanded().showingResult()
        #expect(!result.isExpanded)
        #expect(result.toggledTools().back() == result)
        let languages = result.back()
        #expect(languages == PopupState(panel: .languages))
        #expect(languages?.back() == PopupState())
        #expect(PopupState().back() == nil)
        #expect(PopupState().toggledExpanded().back() == PopupState())
    }

    @Test func enginesLeadBackToLanguagesAndKeepTheResult() {
        let engines = PopupState().opening(.languages).showingResult().opening(.engines)
        #expect(engines.back()?.panel == .languages)
        #expect(engines.back()?.result == .text)
        #expect(engines.leavingPanel().leavingPanel().panel == .actions)
    }

    @Test func askingReturnsToTheQuestionThenToTheStart() {
        let answered = PopupState(hasInput: true).asking().showingResult()
        #expect(!answered.showsInput)
        let question = answered.back()
        #expect(question?.showsInput == true)
        #expect(question?.isAsking == true)
        let start = question?.back()
        #expect(start?.isAsking == false)
        #expect(start?.back() == nil)
    }

    @Test func editingShowsTheInputUntilBackOrAResult() {
        let editing = PopupState().showingResult().editing()
        #expect(editing.showsInput)
        #expect(editing.back()?.result == .text)
        #expect(editing.back()?.showsInput == false)
        #expect(!editing.showingResult().showsInput)
    }

    @Test func shortListKeepsTheSelectedOptionVisible() {
        let all = ["a", "b", "c", "d"]
        #expect(PopupState.shortList(all, selected: nil) == ["a", "b", "c"])
        #expect(PopupState.shortList(all, selected: "b") == ["a", "b", "c"])
        #expect(PopupState.shortList(all, selected: "d") == ["a", "b", "d"])
        #expect(PopupState.shortList(all, selected: "x") == ["a", "b", "c"])
        #expect(PopupState.shortList(["a"], selected: "a") == ["a"])
    }

    @Test func onlyAVisiblePopupKeepsOrClosesItsState() {
        func decide(_ visible: Bool, drop: Bool = false, bubble: Bool = false, text: Bool = false) -> PopupRelaunch {
            PopupRelaunch.decide(wasVisible: visible, isDrop: drop, isBubbleClick: bubble, hasText: text)
        }
        #expect(decide(true, bubble: true) == .close)
        #expect(decide(true, bubble: true, text: true) == .close)
        #expect(decide(true) == .keep)
        #expect(decide(true, text: true) == .restart)
        #expect(decide(true, drop: true, bubble: true) == .restart)
        #expect(decide(false, bubble: true) == .restart)
    }

    @Test func targetsStartWithTheOppositeLanguageAndEndWithTheSource() {
        func targets(_ text: String, _ preferred: TranslationLanguage = .auto) -> [TranslationLanguage] {
            SmartLanguageOrder.targets(
                for: text, defaultTarget: preferred, uiLanguage: .arabic,
                recent: [.turkish], pinned: TranslationLanguage.defaultPinned
            )
        }
        let forArabic = targets(arabicLine)
        #expect(Array(forArabic.prefix(2)) == [.english, .turkish])
        #expect(forArabic.last == .arabic)
        #expect(!forArabic.contains(.auto))
        #expect(forArabic.count == TranslationLanguage.allCases.count - 1)
        #expect(targets(englishLine).first == .arabic)
        #expect(targets(englishLine, .french).first == .french)
        #expect(targets(arabicLine, .arabic).first == .english)
    }

    @Test func popupSitsBesideTheBubbleAndGrowsFromItsEdge() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let bubble = CGRect(x: 1364, y: 400, width: 76, height: 76)
        let size = CGSize(width: 300, height: 80)
        let placed = PopupPlacement.besideBubble(bubble, edge: .right, size: size, visibleFrame: screen)
        #expect(placed.frame.maxX == screen.maxX - 10)
        let grown = PopupPlacement.resized(
            placed.frame, to: CGSize(width: 420, height: 300), pin: placed.pin, visibleFrame: screen
        )
        #expect(grown.maxX == placed.frame.maxX)
        #expect(grown.maxY == placed.frame.maxY)
    }

    @Test func popupNearTheBottomOpensAboveAndStaysInside() {
        let screen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 300, height: 80)
        let placed = PopupPlacement.nearPoint(CGPoint(x: -20, y: 40), size: size, visibleFrame: screen)
        #expect(placed.pin.growsUp)
        #expect(placed.frame.minY == CGFloat(56))
        #expect(placed.frame.maxX == CGFloat(-8))
        let grown = PopupPlacement.resized(
            placed.frame, to: CGSize(width: 300, height: 2000), pin: placed.pin, visibleFrame: screen
        )
        #expect(grown.minY == CGFloat(8))
    }

    @Test func morphAnchorYMapsCocoaBubbleMidYToClampedSwiftUIAnchor() {
        let popup = CGRect(x: 1000, y: 200, width: 320, height: 400)
        // Exact center -> 0.5
        #expect(abs(PopupPlacement.morphAnchorY(bubbleMidY: 400, popupFrame: popup) - 0.5) < 0.001)
        // Quarter down from top (Cocoa y = 500 = 200 + 300) -> 0.25
        #expect(abs(PopupPlacement.morphAnchorY(bubbleMidY: 500, popupFrame: popup) - 0.25) < 0.001)
        // Above top edge -> clamped to 0.12
        #expect(PopupPlacement.morphAnchorY(bubbleMidY: 700, popupFrame: popup) == 0.12)
        // Below bottom edge -> clamped to 0.88
        #expect(PopupPlacement.morphAnchorY(bubbleMidY: 100, popupFrame: popup) == 0.88)
        // Zero height does not produce NaN/Inf
        let zeroPopup = CGRect(x: 0, y: 100, width: 200, height: 0)
        let safe = PopupPlacement.morphAnchorY(bubbleMidY: 100, popupFrame: zeroPopup)
        #expect(safe.isFinite && safe == 0.88)
    }
}
