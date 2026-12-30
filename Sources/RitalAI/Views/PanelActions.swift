import AppKit
import RitalAICore
import SwiftUI

/// The only place for the popup's radii, spacing, sizes and motion.
enum PopupTokens {
    static let popupRadius: CGFloat = 18
    static let cardRadius: CGFloat = 12
    static let tileRadius: CGFloat = 10
    static let space: CGFloat = 6
    static let padding: CGFloat = 10
    /// Content widths; with the padding the popup stays within about 430.
    static let wideWidth: CGFloat = 400
    static let emptyWidth: CGFloat = 356
    static let rowLimit: CGFloat = 408
    static let minWidth: CGFloat = 200
    static let resultMaxHeight: CGFloat = 240
    static let spring = AuraMotion.surface
    static let exit = AuraMotion.exit
    static let reducedFade = AuraMotion.reduced
}

/// Shared actions between Quick Popup and Full Quick Panel.
public struct PanelActions {
    public var run: (WritingAction, WritingTone?, TranslationLanguage?) -> Void = { _, _, _ in }
    public var runCustom: (CustomPrompt) -> Void = { _ in }
    public var ask: () -> Void = {}
    public var followUp: () -> Void = {}
    public var stop: () -> Void = {}
    public var replace: () -> Void = {}
    public var copy: () -> Void = {}
    public var copyInput: () -> Void = {}
    public var copyOCR: () -> Void = {}
    public var translateOutput: () -> Void = {}
    public var regenerate: () -> Void = {}
    public var switchEngine: (TranslationEngine) -> Void = { _ in }
    public var switchLanguage: (TranslationLanguage) -> Void = { _ in }
    public var completeAppleTranslation: (UUID, Result<String, Error>) -> Void = { _, _ in }
    public var convert: () -> Void = {}
    public var dictionary: () -> Void = {}
    public var wikipedia: () -> Void = {}
    public var external: (ExternalExtension) -> Void = { _ in }
    public var circleToSearch: () -> Void = {}
    public var switchScope: (TextScope) -> Void = { _ in }
    public var speak: (String) -> Void = { _ in }
    public var back: () -> Void = {}
    public var expand: () -> Void = {}
    public var collapse: () -> Void = {}
    public var close: () -> Void = {}
    public var requestKeyboard: () -> Void = {}
    public var requestAccessibility: () -> Void = {}
    public var openSettings: () -> Void = {}
    /// Settings' main page; `openSettings` goes to the AI page, for key and source problems.
    public var openSettingsHome: () -> Void = {}
    public var copySmartValue: (String) -> Void = { _ in }
    public var sizeChanged: (CGSize) -> Void = { _ in }
    public var resetResult: () -> Void = {}
    public var openMenu: (MenuView) -> Void = { _ in }
    public var openTool: (String) -> Void = { _ in }
    public var runChip: (Int) -> Void = { _ in }
    public var replaceText: (String) -> Void = { _ in }

    public init(
        run: @escaping (WritingAction, WritingTone?, TranslationLanguage?) -> Void = { _, _, _ in },
        runCustom: @escaping (CustomPrompt) -> Void = { _ in },
        ask: @escaping () -> Void = {},
        followUp: @escaping () -> Void = {},
        stop: @escaping () -> Void = {},
        replace: @escaping () -> Void = {},
        copy: @escaping () -> Void = {},
        copyInput: @escaping () -> Void = {},
        copyOCR: @escaping () -> Void = {},
        translateOutput: @escaping () -> Void = {},
        regenerate: @escaping () -> Void = {},
        switchEngine: @escaping (TranslationEngine) -> Void = { _ in },
        switchLanguage: @escaping (TranslationLanguage) -> Void = { _ in },
        completeAppleTranslation: @escaping (UUID, Result<String, Error>) -> Void = { _, _ in },
        convert: @escaping () -> Void = {},
        dictionary: @escaping () -> Void = {},
        wikipedia: @escaping () -> Void = {},
        external: @escaping (ExternalExtension) -> Void = { _ in },
        circleToSearch: @escaping () -> Void = {},
        switchScope: @escaping (TextScope) -> Void = { _ in },
        speak: @escaping (String) -> Void = { _ in },
        back: @escaping () -> Void = {},
        expand: @escaping () -> Void = {},
        collapse: @escaping () -> Void = {},
        close: @escaping () -> Void = {},
        requestKeyboard: @escaping () -> Void = {},
        requestAccessibility: @escaping () -> Void = {},
        openSettings: @escaping () -> Void = {},
        copySmartValue: @escaping (String) -> Void = { _ in },
        sizeChanged: @escaping (CGSize) -> Void = { _ in }
    ) {
        self.run = run
        self.runCustom = runCustom
        self.ask = ask
        self.followUp = followUp
        self.stop = stop
        self.replace = replace
        self.copy = copy
        self.copyInput = copyInput
        self.copyOCR = copyOCR
        self.translateOutput = translateOutput
        self.regenerate = regenerate
        self.switchEngine = switchEngine
        self.switchLanguage = switchLanguage
        self.completeAppleTranslation = completeAppleTranslation
        self.convert = convert
        self.dictionary = dictionary
        self.wikipedia = wikipedia
        self.external = external
        self.circleToSearch = circleToSearch
        self.switchScope = switchScope
        self.speak = speak
        self.back = back
        self.expand = expand
        self.collapse = collapse
        self.close = close
        self.requestKeyboard = requestKeyboard
        self.requestAccessibility = requestAccessibility
        self.openSettings = openSettings
        self.copySmartValue = copySmartValue
        self.sizeChanged = sizeChanged
    }
}

typealias PopupActions = PanelActions
