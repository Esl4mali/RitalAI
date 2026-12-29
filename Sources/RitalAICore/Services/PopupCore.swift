import CoreGraphics
import Foundation

// Logic of the one popup, without any UI types. Mirrors android/.../core/popup.

public enum SmartAction: Equatable, Sendable {
    case write(WritingAction)
    /// Offline conversion of a colour, unit, currency, sum or JSON.
    case convert

    /// Stable id, also used as the key for the local use counts.
    public var id: String {
        switch self {
        case .write(let action): return action.rawValue
        case .convert: return "convert"
        }
    }
}

/// Orders the popup's actions. The first three are the ones shown before "More".
public enum SmartActionRanker {
    public static let visibleCount = 3
    private static let longTextCharacters = 160
    private static let maxUsageBonus = 3
    private static let usesPerBonus = 4
    /// Enough to tell the language, and cheap to repeat while an answer streams.
    private static let detectionPrefix = 600

    /// `enabled` is the user's order, already without disabled tools.
    public static func rank(
        text: String,
        uiLanguage: AppLanguage,
        enabled: [WritingAction],
        isEditable: Bool = false,
        hasConversion: Bool = false,
        useCounts: [String: Int] = [:]
    ) -> [SmartAction] {
        let foreign = isForeign(text, uiLanguage: uiLanguage)
        let long = text.trimmingCharacters(in: .whitespacesAndNewlines).count >= longTextCharacters

        // Decided by the text alone; habits can never move these.
        let signal: [WritingAction]
        if hasConversion {
            signal = []
        } else if foreign && isEditable {
            signal = [.translate, .fixGrammar, .rewrite]
        } else if foreign {
            signal = [.translate]
        } else if isEditable {
            signal = [.fixGrammar, .rewrite, .translate]
        } else if long {
            signal = [.summarize]
        } else {
            signal = []
        }
        let strong = signal.filter { enabled.contains($0) }

        // Correcting text the user can't edit is rarely useful, so reading tools follow a strong signal.
        let readOnlySignal = !isEditable && (hasConversion || foreign || long)
        let hints: [WritingAction] = readOnlySignal ? [.translate, .summarize, .explain] : []

        var rest: [WritingAction] = []
        for action in hints.filter({ enabled.contains($0) }) + enabled
        where !rest.contains(action) && !strong.contains(action) {
            rest.append(action)
        }
        let scored = rest.enumerated().map { index, action in
            (action: action, index: index, score: index - usageBonus(useCounts[action.rawValue] ?? 0))
        }
        let ordered = scored
            .sorted { ($0.score, $0.index) < ($1.score, $1.index) }
            .map { $0.action }

        let conversion: [SmartAction] = hasConversion ? [.convert] : []
        return conversion + (strong + ordered).map { SmartAction.write($0) }
    }

    /// Frequent tools climb a few places at most.
    private static func usageBonus(_ count: Int) -> Int {
        min(max(count / usesPerBonus, 0), maxUsageBonus)
    }

    public static func isForeign(_ text: String, uiLanguage: AppLanguage) -> Bool {
        let sample = String(text.prefix(detectionPrefix))
        guard sample.contains(where: { $0.isLetter }) else { return false }
        let detected = LanguageDetector.detectSourceISO(for: sample)
        switch uiLanguage {
        case .arabic:
            // One foreign word inside an Arabic sentence doesn't make the sentence foreign.
            return detected == "fa" || detected == "ur" || !LanguageDetector.containsMostlyArabic(sample)
        case .english:
            return detected != "en"
        }
    }
}

/// Counts only: no text, no time, nothing that leaves the device.
public enum ActionUsage {
    private static let maxCount = 40

    public static func record(_ counts: [String: Int], id: String) -> [String: Int] {
        var next = counts
        next[id, default: 0] += 1
        // Halving keeps old habits from outweighing new ones for ever.
        guard next[id, default: 0] > maxCount else { return next }
        return next.mapValues { $0 / 2 }.filter { $0.value > 0 }
    }
}

public enum SmartLanguageOrder {
    private static let maxRecent = 6

    /// Every target, best first. The text's own language goes last.
    public static func targets(
        for inputText: String,
        defaultTarget: TranslationLanguage,
        uiLanguage: AppLanguage,
        recent: [TranslationLanguage],
        pinned: [TranslationLanguage]
    ) -> [TranslationLanguage] {
        let text = String(inputText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
        let arabicFirst = text.isEmpty
            ? uiLanguage == .arabic
            : !LanguageDetector.containsMostlyArabic(text)
        let pair: [TranslationLanguage] = arabicFirst ? [.arabic, .english] : [.english, .arabic]

        var ordered: [TranslationLanguage] = []
        for language in [defaultTarget] + pair + recent + pinned + TranslationLanguage.allCases
        where language != .auto && !ordered.contains(language) {
            ordered.append(language)
        }

        guard text.contains(where: { $0.isLetter }) else { return ordered }
        let source = LanguageDetector.detectSourceISO(for: text).split(separator: "-").first.map(String.init)
        return ordered.filter { $0.isoCode != source } + ordered.filter { $0.isoCode == source }
    }

    public static func recordRecent(
        _ recent: [TranslationLanguage],
        used: TranslationLanguage
    ) -> [TranslationLanguage] {
        guard used != .auto else { return recent }
        return Array(([used] + recent.filter { $0 != used && $0 != .auto }).prefix(maxRecent))
    }
}

/// What the single row of the popup is offering.
public enum PopupPanel: Equatable, Sendable {
    case actions, languages, tones, engines, ask
}

/// What is shown below the row.
public enum PopupResult: Equatable, Sendable {
    case none, text, conversion
}

/// Stages of the one popup. This only decides what is visible and where Back leads.
public struct PopupState: Equatable, Sendable {
    public var panel: PopupPanel
    /// "More" or "…" is open, so the row lists every option instead of the best three.
    public var isExpanded: Bool
    public var result: PopupResult
    /// The "…" under a result.
    public var showsTools: Bool
    /// Opened without text, so the input stays available for editing.
    public var hasInput: Bool
    /// Opened empty and the user tapped Ask, so the input is a question.
    public var isAsking: Bool
    /// The preview of the text was tapped.
    public var isEditing: Bool

    public init(
        panel: PopupPanel = .actions,
        isExpanded: Bool = false,
        result: PopupResult = .none,
        showsTools: Bool = false,
        hasInput: Bool = false,
        isAsking: Bool = false,
        isEditing: Bool = false
    ) {
        self.panel = panel
        self.isExpanded = isExpanded
        self.result = result
        self.showsTools = showsTools
        self.hasInput = hasInput
        self.isAsking = isAsking
        self.isEditing = isEditing
    }

    public var showsInput: Bool {
        isEditing || (hasInput && result == .none)
    }

    private func with(_ change: (inout PopupState) -> Void) -> PopupState {
        var copy = self
        change(&copy)
        return copy
    }

    public func toggledExpanded() -> PopupState { with { $0.isExpanded.toggle() } }
    public func toggledTools() -> PopupState { with { $0.showsTools.toggle() } }

    public func opening(_ next: PopupPanel) -> PopupState {
        with {
            $0.panel = next
            $0.isExpanded = false
            $0.showsTools = false
            $0.isAsking = false
            $0.isEditing = false
        }
    }

    /// The Back tile in the row: other options, same result. Engines are reached from a translation.
    public func leavingPanel() -> PopupState {
        opening(panel == .engines ? .languages : .actions)
    }

    public func editing() -> PopupState { with { $0.isEditing = true } }

    public func asking() -> PopupState {
        with {
            $0.hasInput = true
            $0.isAsking = true
            $0.isExpanded = false
        }
    }

    public func showingResult(_ kind: PopupResult = .text) -> PopupState {
        with {
            $0.result = kind
            $0.isExpanded = false
            $0.showsTools = false
            $0.isEditing = false
        }
    }

    /// One stage back, or nil when the popup should close.
    public func back() -> PopupState? {
        if showsTools { return with { $0.showsTools = false } }
        if isEditing { return with { $0.isEditing = false } }
        if panel == .engines { return leavingPanel() }
        if isExpanded { return with { $0.isExpanded = false } }
        if result != .none { return with { $0.result = .none } }
        if isAsking { return with { $0.isAsking = false } }
        if panel != .actions { return leavingPanel() }
        return nil
    }

    /// The best three options, always keeping the selected one in sight.
    public static func shortList<T: Equatable>(_ all: [T], selected: T?) -> [T] {
        let best = Array(all.prefix(SmartActionRanker.visibleCount))
        guard let selected, !best.contains(selected), all.contains(selected) else { return best }
        return best.dropLast() + [selected]
    }
}

public enum PopupRelaunch: Equatable, Sendable {
    case keep, close, restart

    /// Once the popup is out of sight, whatever it held belongs to an earlier moment, so it starts
    /// afresh. A drop always does. A bubble click on a visible popup closes it.
    public static func decide(wasVisible: Bool, isDrop: Bool, isBubbleClick: Bool, hasText: Bool) -> PopupRelaunch {
        if isDrop || !wasVisible { return .restart }
        if isBubbleClick { return .close }
        return hasText ? .restart : .keep
    }
}

/// Which edges stay put while the popup changes size.
public struct PopupPin: Equatable, Sendable {
    public enum Horizontal: Equatable, Sendable { case left, center, right }

    public var horizontal: Horizontal
    /// Placed above its anchor, so it grows upwards.
    public var growsUp: Bool

    public init(horizontal: Horizontal = .center, growsUp: Bool = false) {
        self.horizontal = horizontal
        self.growsUp = growsUp
    }
}

/// Geometry in Cocoa screen coordinates (y grows upwards).
public enum PopupPlacement {
    private static let margin: CGFloat = 8
    private static let gap: CGFloat = 8

    public static func besideBubble(
        _ bubble: CGRect,
        edge: BubbleEdge,
        size: CGSize,
        visibleFrame: CGRect
    ) -> (frame: CGRect, pin: PopupPin) {
        let edgeInset: CGFloat = 10
        let x = edge == .right
            ? visibleFrame.maxX - edgeInset - size.width
            : visibleFrame.minX + edgeInset
        // Center the initial bar vertically on the hidden bubble, then pin to grow away from the nearer edge.
        let top = bubble.midY + size.height / 2
        let growsUp = (top - 260) < visibleFrame.minY + margin
            && (bubble.midY - visibleFrame.minY) < (visibleFrame.maxY - bubble.midY)
        let y = growsUp ? bubble.midY - size.height / 2 : top - size.height
        let frame = clamped(CGRect(x: x, y: y, width: size.width, height: size.height), visibleFrame)
        return (frame, PopupPin(horizontal: edge == .right ? .right : .left, growsUp: growsUp))
    }

    /// Centred on the screen under the paragraph the icon was dropped on; above it when there is no room.
    public static func underTarget(
        _ target: CGRect,
        size: CGSize,
        visibleFrame: CGRect
    ) -> (frame: CGRect, pin: PopupPin) {
        let fitsBelow = target.minY - gap - size.height >= visibleFrame.minY + margin
        let y = fitsBelow ? target.minY - gap - size.height : target.maxY + gap
        let frame = clamped(
            CGRect(x: visibleFrame.midX - size.width / 2, y: y, width: size.width, height: size.height),
            visibleFrame
        )
        return (frame, PopupPin(horizontal: .center, growsUp: !fitsBelow))
    }

    /// Below the cursor so it grows away from it; above when there is no room below.
    public static func nearPoint(
        _ point: CGPoint,
        size: CGSize,
        visibleFrame: CGRect,
        offset: CGFloat = 16
    ) -> (frame: CGRect, pin: PopupPin) {
        let fitsBelow = point.y - offset - size.height >= visibleFrame.minY + margin
        let y = fitsBelow ? point.y - offset - size.height : point.y + offset
        let frame = clamped(
            CGRect(x: point.x - size.width / 2, y: y, width: size.width, height: size.height),
            visibleFrame
        )
        return (frame, PopupPin(horizontal: .center, growsUp: !fitsBelow))
    }

    public static func resized(
        _ current: CGRect,
        to size: CGSize,
        pin: PopupPin,
        visibleFrame: CGRect,
        margin: CGFloat = 8
    ) -> CGRect {
        let x: CGFloat
        switch pin.horizontal {
        case .left: x = current.minX
        case .center: x = current.midX - size.width / 2
        case .right: x = current.maxX - size.width
        }
        let y = pin.growsUp ? current.minY : current.maxY - size.height
        return clamped(CGRect(x: x, y: y, width: size.width, height: size.height), visibleFrame, margin: margin)
    }

    /// Converts a bubble vertical midpoint (Cocoa bottom-up) to SwiftUI's normalized top-down Y anchor (`0.12...0.88`).
    public static func morphAnchorY(bubbleMidY: CGFloat, popupFrame: CGRect) -> CGFloat {
        let normalized = 1.0 - (bubbleMidY - popupFrame.minY) / max(popupFrame.height, 1)
        return min(max(normalized, 0.12), 0.88)
    }

    private static func clamped(_ frame: CGRect, _ visibleFrame: CGRect, margin: CGFloat = PopupPlacement.margin) -> CGRect {
        let origin = GeometryMath.clampPanelOrigin(
            preferred: frame.origin,
            panelSize: frame.size,
            visibleFrame: visibleFrame,
            margin: margin
        )
        return CGRect(origin: origin, size: frame.size)
    }
}
