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
