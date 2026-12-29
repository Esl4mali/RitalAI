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
        store.menuItems = [.fix, .ask]
        store.freeModel = "m"
        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.menuItems == [.fix, .ask])
        #expect(reloaded.freeModel == "m")
    }

    @Test func theOldDefaultMenuDropsImproveButAChoiceStays() throws {
        let (store, defaults) = try makeStore()
        store.menuItems = [.translate, .improve, .understand, .reply, .ask]
        #expect(SettingsStore(defaults: defaults).menuItems == MenuItem.defaults)
        store.menuItems = [.translate, .understand, .reply, .ask, .improve]
        #expect(SettingsStore(defaults: defaults).menuItems.contains(.improve))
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
