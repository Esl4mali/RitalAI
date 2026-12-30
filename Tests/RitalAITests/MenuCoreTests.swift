import Foundation
import Testing
@testable import RitalAICore

@Suite("Menu core")
@MainActor
struct MenuCoreTests {
    private func makeStore() throws -> (SettingsStore, UserDefaults) {
        let suite = "ritalai-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: "rital.migratedLegacy")
        return (SettingsStore(defaults: defaults), defaults)
    }

    @Test func repliesAreReadFromTheJSONInsideTheAnswer() {
        let answer = "```json\n[{\"label\":\"Yes\",\"reply\":\"Sure\"},{\"label\":\"\",\"reply\":\"x\"},{\"label\":\"No\",\"reply\":\"Sorry\"}]\n```"
        #expect(SmartReplies.parse(answer).map(\.label) == ["Yes", "No"])
        #expect(SmartReplies.parse("plain text").isEmpty)
        #expect(SmartReplies.parse("] [").isEmpty)
    }

    @Test func theBounceStartsAtZeroOvershootsAndSettles() {
        #expect(Springs.bounce(0) == 0)
        #expect(Springs.bounce(1) == 1)
        #expect(Springs.bounce(0.4) > 1.1)
    }

    @Test func defaultsMatchAndroidAndSurviveAReload() throws {
        let (store, defaults) = try makeStore()
        #expect(store.autoTranslate && store.hideBubbleWhenIdle)
        #expect(store.uiScale == 100 && store.motionSeconds == 0.9 && store.uiOpacity == 1)
        #expect(store.menuItems == MenuItem.defaults)
        store.menuItems = ["improve", "ask"]
        store.freeModel = "m"
        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.menuItems == ["improve", "ask"])
        #expect(reloaded.freeModel == "m")
    }

    @Test func theOldDefaultMenuDropsImproveButAChoiceStays() throws {
        let (store, defaults) = try makeStore()
        store.menuItems = ["translate", "improve", "understand", "reply", "ask"]
        #expect(SettingsStore(defaults: defaults).menuItems == MenuItem.defaults)
        store.menuItems = ["translate", "understand", "reply", "ask", "improve"]
        #expect(SettingsStore(defaults: defaults).menuItems.contains("improve"))
    }

    @Test func mergedToolsMoveToTheOneThatHoldsThem() {
        #expect(MenuItem.restored(from: ["fix", "ask", "summarize", "understand"]) == ["improve", "ask", "understand"])
    }

    @Test func aToolGoesToTheMenuToMoreOrAwayAndTheMenuHasALimit() throws {
        let (store, _) = try makeStore()
        let mine = CustomPrompt(title: "Mine", instruction: "do")
        store.customPrompts = [mine]
        let id = mine.id.uuidString
        #expect(store.tools(in: .more) == ["improve", "lookup", "visual", "edit", "fullPanel", id])
        store.setPlace(id, .menu)
        store.setPlace("improve", .menu)
        #expect(store.tools(in: .menu) == MenuItem.defaults + [id])
        store.setPlace("reply", .hidden)
        #expect(store.disabledServices == [.smartReply])
        store.setPlace("reply", .menu)
        #expect(store.place(of: "reply") == .menu)
        store.deleteTool(id)
        #expect(!store.toolIDs.contains(id))
    }

    @Test func toolsMoveInsideTheirPlaceAndKeepTheirLastChoice() throws {
        let (store, defaults) = try makeStore()
        store.moveTool("translate", by: -1)
        #expect(store.toolOrder.isEmpty)
        store.moveTool("lookup", by: -1)
        #expect(Array(store.tools(in: .more).prefix(2)) == ["lookup", "improve"])
        #expect(store.tools(in: .menu) == MenuItem.defaults)
        #expect(Set(store.serviceOrder) == Set(WritingAction.customizableServices))
        for choice in ["summarize", "bullets", "explain"] { store.setChoice(choice, of: "understand", on: false) }
        #expect(store.visibleChoices(of: "understand") == ["explain"])
        store.setPlace("improve", .hidden)
        #expect(!store.isShown("rewrite") && store.isShown("explain"))
        #expect(SettingsStore(defaults: defaults).tools(in: .hidden) == ["improve"])
    }

    @Test func toolNamesAreSavedAndReset() throws {
        let (store, _) = try makeStore()
        store.editTool("reply", title: " Answer ", instruction: "be brief")
        #expect(store.toolTitle("reply") == "Answer")
        #expect(store.customServicePrompts["smartReply"] == "be brief")
        store.resetTools()
        #expect(store.toolTitle("reply") == store.l10n.toolName("reply"))
    }

    @Test func repliesWrittenWithLabelsNeverShowThem() {
        let yes = SmartReplies.Reply(label: "موافقة", text: "تمام.")
        let no = SmartReplies.Reply(label: "اعتذار", text: "آسف.")
        for answer in [
            "**Label:** موافقة\n**Reply:** تمام.\n\n**Label:** اعتذار\n**Reply:** آسف.",
            "1. **Label:** موافقة **Reply:** تمام.\n2. **Label:** اعتذار **Reply:** آسف.",
            "**موافقة:** تمام.\n\n**اعتذار:** آسف.",
            "{\"label\":\"موافقة\",\"reply\":\"@Ahmed، تمام.\"}\n{\"label\":\"اعتذار\",\"reply\":\"آسف.\"}",
        ] { #expect(SmartReplies.parse(answer) == [yes, no]) }
    }

    @Test func markdownMarksAreDroppedButNotFromCodeOrMarkedText() {
        #expect(PlainText.of("## Title\n* **One:** a\n* two * 3") == "Title\n• One: a\n• two * 3")
        #expect(PlainText.of("```\n# x\n```") == "```\n# x\n```")
        #expect(PlainText.of("**hi**", source: "**أهلا**") == "**hi**")
        #expect(PlainText.of("an *important* word, و*كلمة* and ***both***") == "an important word, وكلمة and both")
        #expect(PlainText.of("5*3*2 and 2 * 3 * 4 and *.txt") == "5*3*2 and 2 * 3 * 4 and *.txt")
        #expect(PlainText.of("See [the site](https://a.com/x_(y)).") == "See the site (https://a.com/x_(y)).")
    }

    @Test func autoTargetSwitchesBetweenTheTwoLanguages() throws {
        let (store, _) = try makeStore()
        #expect(store.autoTarget(for: "مرحبا بك") == .english)
        #expect(store.autoTarget(for: "hello there") == .arabic)
    }

    @Test func aBlankIconColorFollowsTheAccent() throws {
        let (store, _) = try makeStore()
        #expect(store.effectiveIconRGB == store.resolvedPrimaryRGB)
        store.iconColor = "#ff0000"
        #expect(store.effectiveIconRGB == RGBColor(r: 1, g: 0, b: 0))
    }
}

@Suite("Menu geometry")
struct MenuGeometryTests {
    @Test func relativeLinesAndRepeatedPairsAreRead() {
        let box = SVGPath.cgPath("m5 8 6 6 h2v-4").boundingBoxOfPath
        #expect(box == CGRect(x: 5, y: 8, width: 8, height: 6))
    }

    @Test func arcsDrawTheWholeCircle() {
        let box = SVGPath.cgPath("M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0").boundingBoxOfPath
        #expect(abs(box.minX - 2) < 0.05 && abs(box.maxX - 22) < 0.05)
        #expect(abs(box.minY - 2) < 0.05 && abs(box.maxY - 22) < 0.05)
    }

    @Test func easingKeepsItsEndsAndRises() {
        #expect(cubicBezierEase(0.45, 0, 0.2, 1, at: 0) == 0)
        #expect(cubicBezierEase(0.45, 0, 0.2, 1, at: 1) == 1)
        #expect(cubicBezierEase(0, 0, 1, 1, at: 0.5) - 0.5 < 0.001)
    }

    @Test func theMenuOpensUnderTheParagraphOrAboveIt() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let size = CGSize(width: 240, height: 130)
        let below = PopupPlacement.underTarget(CGRect(x: 100, y: 500, width: 300, height: 60), size: size, visibleFrame: screen)
        #expect(below.frame.origin == CGPoint(x: 380, y: 362))
        #expect(!below.pin.growsUp)
        let above = PopupPlacement.underTarget(CGRect(x: 100, y: 40, width: 300, height: 60), size: size, visibleFrame: screen)
        #expect(above.frame.minY == 108)
        #expect(above.pin.growsUp)
    }
}
