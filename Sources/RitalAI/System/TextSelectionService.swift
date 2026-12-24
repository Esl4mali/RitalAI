import AppKit
import ApplicationServices
import RitalAICore
import CoreGraphics
import Foundation

public enum DropCaptureStatus {
    case found
    case foundViaOCR
    case accessibilityNotGranted
    case noTextAtPoint
}

public struct HoveredTextTarget: @unchecked Sendable {
    public let text: String
    public let cocoaFrame: CGRect
    public let element: AXUIElement
    public let app: NSRunningApplication?
    public let isEditable: Bool
    public let characterRange: CFRange?
    public let scopes: CapturedTextScopes
    public let isFromOCR: Bool

    public init(
        text: String,
        cocoaFrame: CGRect,
        element: AXUIElement,
        app: NSRunningApplication?,
        isEditable: Bool,
        characterRange: CFRange?,
        scopes: CapturedTextScopes,
        isFromOCR: Bool = false
    ) {
        self.text = text
        self.cocoaFrame = cocoaFrame
        self.element = element
        self.app = app
        self.isEditable = isEditable
        self.characterRange = characterRange
        self.scopes = scopes
        self.isFromOCR = isFromOCR
    }
}

public struct TextDropResult {
    public let text: String?
    public let targetApp: NSRunningApplication?
    public let isReplaceable: Bool
    public let wasAlreadySelected: Bool
    public let status: DropCaptureStatus
}

@MainActor
public enum TextSelectionService {
    private struct PasteboardSnapshot {
        let items: [[NSPasteboard.PasteboardType: Data]]
    }

    private nonisolated static let editableRoles: Set<String> = [
        "AXTextArea", "AXTextField", "AXSearchField", "AXComboBox"
    ]

    private nonisolated static let nonTextInteractiveRoles: Set<String> = [
        "AXButton", "AXLink", "AXMenuItem", "AXToolbar", "AXScrollBar", "AXPopUpButton"
    ]

    private static var enhancedAXPIDs: Set<pid_t> = []

    private static func asAXValue(_ ref: CFTypeRef) -> AXValue? {
        CFGetTypeID(ref) == AXValueGetTypeID() ? (ref as! AXValue) : nil
    }

    private static func asAXUIElement(_ ref: CFTypeRef) -> AXUIElement? {
        CFGetTypeID(ref) == AXUIElementGetTypeID() ? (ref as! AXUIElement) : nil
    }

    private nonisolated static func configureTimeout(_ element: AXUIElement, seconds: Float = 0.25) {
        AXUIElementSetMessagingTimeout(element, seconds)
    }

    /// Background-safe AX probe under `cocoaPoint` (never blocks @MainActor on sluggish Electron/PDF apps).
    public nonisolated static func probeTextElementBackground(
        at cocoaPoint: CGPoint,
        preferredScope: TextScope = .paragraph,
        primaryHeight: CGFloat,
        screenSize: CGSize
    ) -> HoveredTextTarget? {
        guard AXIsProcessTrusted(), primaryHeight > 0 else { return nil }

        let offsets: [CGPoint] = [
            .zero,
            CGPoint(x: 0, y: 6),
            CGPoint(x: 0, y: -6),
            CGPoint(x: 10, y: 0),
            CGPoint(x: -10, y: 0)
        ]

        let systemWide = AXUIElementCreateSystemWide()
        configureTimeout(systemWide, seconds: 0.25)
        for offset in offsets {
            let probePoint = CGPoint(x: cocoaPoint.x + offset.x, y: cocoaPoint.y + offset.y)
            let cgPoint = GeometryMath.cocoaPointToQuartz(probePoint, primaryScreenHeight: primaryHeight)

            var hitObj: AXUIElement?
            guard AXUIElementCopyElementAtPosition(systemWide, Float(cgPoint.x), Float(cgPoint.y), &hitObj) == .success,
                  let hitEl = hitObj else {
                continue
            }
            configureTimeout(hitEl, seconds: 0.25)

            let app = runningAppNonisolated(for: hitEl)
            // 1. Parameterized word / sentence / paragraph range under cursor
            var pt = cgPoint
            if let axPt = AXValueCreate(.cgPoint, &pt) {
                var rangeObj: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(hitEl, kAXRangeForPositionParameterizedAttribute as CFString, axPt, &rangeObj) == .success,
                   let rangeObj, let axRange = asAXValueNonisolated(rangeObj) {
                    var charRange = CFRange(location: 0, length: 0)
                    if AXValueGetValue(axRange, .cfRange, &charRange), charRange.location >= 0 {
                        if let target = extractParameterizedTargetNonisolated(
                            from: hitEl,
                            charIndex: charRange.location,
                            app: app,
                            primaryHeight: primaryHeight,
                            preferredScope: preferredScope
                        ) {
                            return target
                        }
                    }
                }
            }

            // 2. Element frame fallback
            let skipRoles: Set<String> = ["AXWindow", "AXToolbar", "AXScrollBar", "AXMenuBar", "AXMenuBarItem", "AXApplication"]
            var current: AXUIElement? = hitEl
            for _ in 0..<3 {
                guard let el = current else { break }
                let role = readStringAttrNonisolated(kAXRoleAttribute, from: el) ?? ""
                if !skipRoles.contains(role),
                   let text = readAnyTextNonisolated(from: el),
                   let quartzFrame = readElementQuartzFrameNonisolated(el),
                   quartzFrame.width >= 8, quartzFrame.height >= 8,
                   quartzFrame.width < screenSize.width * 0.94,
                   quartzFrame.height < screenSize.height * 0.82 {
                    let cocoaFrame = GeometryMath.quartzRectToCocoa(quartzFrame, primaryScreenHeight: primaryHeight)
                    let extracted = TextScopeExtractor.extract(from: text, utf16Index: 0, preferredScope: preferredScope)
                    let chosenText = extracted.scopes.activeText.isEmpty ? text : extracted.scopes.activeText
                    return HoveredTextTarget(
                        text: chosenText,
                        cocoaFrame: cocoaFrame,
                        element: el,
                        app: app,
                        isEditable: isEditableNonisolated(el),
                        characterRange: nil,
                        scopes: extracted.scopes,
                        isFromOCR: false
                    )
                }
                var parentObj: CFTypeRef?
                if AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parentObj) == .success,
                   let parentObj, let parentEl = asAXUIElementNonisolated(parentObj) {
                    configureTimeout(parentEl, seconds: 0.25)
                    current = parentEl
                } else {
                    current = nil
                }
            }
        }
        return nil
    }

    private nonisolated static func asAXValueNonisolated(_ ref: CFTypeRef) -> AXValue? {
        CFGetTypeID(ref) == AXValueGetTypeID() ? (ref as! AXValue) : nil
    }

    private nonisolated static func asAXUIElementNonisolated(_ ref: CFTypeRef) -> AXUIElement? {
        CFGetTypeID(ref) == AXUIElementGetTypeID() ? (ref as! AXUIElement) : nil
    }

    private nonisolated static func runningAppNonisolated(for element: AXUIElement) -> NSRunningApplication? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid != 0 else { return nil }
        guard pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        return NSRunningApplication(processIdentifier: pid)
    }

    private nonisolated static func readStringAttrNonisolated(_ attr: String, from element: AXUIElement) -> String? {
        var obj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &obj) == .success,
              let str = obj as? String else { return nil }
        return str
    }

    private nonisolated static func readAnyTextNonisolated(from element: AXUIElement) -> String? {
        for attr in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
            if let str = readStringAttrNonisolated(attr, from: element) {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private nonisolated static func isEditableNonisolated(_ element: AXUIElement) -> Bool {
        if let role = readStringAttrNonisolated(kAXRoleAttribute, from: element), editableRoles.contains(role) {
            return true
        }
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success,
           settable.boolValue {
            let role = readStringAttrNonisolated(kAXRoleAttribute, from: element) ?? ""
            return !nonTextInteractiveRoles.contains(role)
        }
        return false
    }

    private nonisolated static func readElementQuartzFrameNonisolated(_ element: AXUIElement) -> CGRect? {
        var posObj: CFTypeRef?
        var sizeObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posObj) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeObj) == .success,
              let posObj, let sizeObj,
              let posVal = asAXValueNonisolated(posObj),
              let sizeVal = asAXValueNonisolated(sizeObj) else {
            return nil
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal, .cgPoint, &origin),
              AXValueGetValue(sizeVal, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private nonisolated static func extractParameterizedTargetNonisolated(
        from element: AXUIElement,
        charIndex: Int,
        app: NSRunningApplication?,
        primaryHeight: CGFloat,
        preferredScope: TextScope
    ) -> HoveredTextTarget? {
        var targetRange: CFRange?
        var extractedText: String?
        var scopes = CapturedTextScopes(activeScope: preferredScope)

        if let fullText = readStringAttrNonisolated(kAXValueAttribute, from: element), !fullText.isEmpty {
            let ns = fullText as NSString
            if charIndex < ns.length {
                let extracted = TextScopeExtractor.extract(from: fullText, utf16Index: charIndex, preferredScope: preferredScope)
                scopes = extracted.scopes
                let chosenNSRange: NSRange?
                switch preferredScope {
                case .word: chosenNSRange = extracted.wordRange ?? extracted.sentenceRange ?? extracted.paragraphRange
                case .sentence: chosenNSRange = extracted.sentenceRange ?? extracted.paragraphRange ?? extracted.wordRange
                case .paragraph: chosenNSRange = extracted.paragraphRange ?? extracted.sentenceRange ?? extracted.wordRange
                }
                if let r = chosenNSRange, r.length > 0 {
                    let sub = ns.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !sub.isEmpty {
                        targetRange = CFRange(location: r.location, length: r.length)
                        extractedText = sub
                    }
                }
            }
        }

        if targetRange == nil {
            let idxNum = charIndex as CFNumber
            var lineNumObj: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(element, kAXLineForIndexParameterizedAttribute as CFString, idxNum, &lineNumObj) == .success,
               let lineNumObj {
                var lineRangeObj: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(element, kAXRangeForLineParameterizedAttribute as CFString, lineNumObj, &lineRangeObj) == .success,
                   let lineRangeObj, let lrVal = asAXValueNonisolated(lineRangeObj) {
                    var lr = CFRange(location: 0, length: 0)
                    if AXValueGetValue(lrVal, .cfRange, &lr), lr.length > 0 {
                        targetRange = lr
                        if let axRange = AXValueCreate(.cfRange, &lr) {
                            var strObj: CFTypeRef?
                            if AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, axRange, &strObj) == .success,
                               let s = strObj as? String {
                                let clean = s.trimmingCharacters(in: .whitespacesAndNewlines)
                                extractedText = clean
                                let localIdx = max(0, charIndex - lr.location)
                                scopes = TextScopeExtractor.extract(from: clean, utf16Index: localIdx, preferredScope: preferredScope).scopes
                            }
                        }
                    }
                }
            }
        }

        guard var finalRange = targetRange,
              let finalText = extractedText, !finalText.isEmpty,
              let axRangeVal = AXValueCreate(.cfRange, &finalRange) else {
            return nil
        }

        var boundsObj: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, axRangeVal, &boundsObj) == .success,
              let boundsObj, let bVal = asAXValueNonisolated(boundsObj) else {
            return nil
        }
        var quartzBounds = CGRect.zero
        guard AXValueGetValue(bVal, .cgRect, &quartzBounds),
              quartzBounds.width >= 8, quartzBounds.height >= 8 else {
            return nil
        }

        let cocoaFrame = GeometryMath.quartzRectToCocoa(quartzBounds, primaryScreenHeight: primaryHeight)
        return HoveredTextTarget(
            text: finalText,
            cocoaFrame: cocoaFrame,
            element: element,
            app: app,
            isEditable: isEditableNonisolated(element),
            characterRange: finalRange,
            scopes: scopes,
            isFromOCR: false
        )
    }

    /// Fast synchronous AX probe under `cocoaPoint` with micro-grid tolerance and paragraph-default multi-granularity capture.
    public static func probeTextElement(at cocoaPoint: CGPoint, preferredScope: TextScope = .paragraph) -> HoveredTextTarget? {
        guard AXIsProcessTrusted() else { return nil }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
        guard primaryHeight > 0 else { return nil }

        let screenSize = NSScreen.screens.first(where: { $0.frame.contains(cocoaPoint) })?.frame.size
            ?? NSScreen.main?.frame.size
            ?? CGSize(width: 1440, height: 900)
        return probeTextElementBackground(
            at: cocoaPoint,
            preferredScope: preferredScope,
            primaryHeight: primaryHeight,
            screenSize: screenSize
        )
    }

    /// Dwell live OCR fallback for PDFs, images, videos, and non-AX Electron surfaces.
    public static func probeTextViaLiveOCR(at cocoaPoint: CGPoint) async -> HoveredTextTarget? {
        guard CGPreflightScreenCaptureAccess() else { return nil }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
        guard primaryHeight > 0 else { return nil }

        let captureRect = CGRect(
            x: cocoaPoint.x - 140,
            y: cocoaPoint.y - 50,
            width: 280,
            height: 100
        )
        let blocks = await ScreenCaptureService.recognizeBlocks(in: captureRect, primaryScreenHeight: primaryHeight)
        guard !blocks.isEmpty else { return nil }

        let bestBlock = blocks.min { a, b in
            let aContains = a.cocoaRect.insetBy(dx: -4, dy: -4).contains(cocoaPoint)
            let bContains = b.cocoaRect.insetBy(dx: -4, dy: -4).contains(cocoaPoint)
            if aContains != bContains { return aContains }
            let da = hypot(a.cocoaRect.midX - cocoaPoint.x, a.cocoaRect.midY - cocoaPoint.y)
            let db = hypot(b.cocoaRect.midX - cocoaPoint.x, b.cocoaRect.midY - cocoaPoint.y)
            return da < db
        }
        guard let block = bestBlock else { return nil }

        let nearbyBlocks = blocks.filter { abs($0.cocoaRect.midY - block.cocoaRect.midY) <= 60 }
        let chosenBlocks = nearbyBlocks.isEmpty ? [block] : nearbyBlocks.sorted { a, b in
            if abs(a.cocoaRect.midY - b.cocoaRect.midY) > 10 { return a.cocoaRect.midY > b.cocoaRect.midY }
            return a.cocoaRect.minX < b.cocoaRect.minX
        }
        let mergedParagraph = chosenBlocks.map { $0.text }.joined(separator: " ")
        let unionRect = chosenBlocks.dropFirst().reduce(chosenBlocks[0].cocoaRect) { $0.union($1.cocoaRect) }
        let idx = (mergedParagraph as NSString).range(of: block.text).location
        let safeIdx = idx == NSNotFound ? 0 : idx
        let extracted = TextScopeExtractor.extract(from: mergedParagraph, utf16Index: safeIdx, preferredScope: .paragraph)
        let finalScopes = CapturedTextScopes(
            word: extracted.scopes.word,
            sentence: block.text,
            paragraph: mergedParagraph,
            activeScope: .paragraph
        )
        return HoveredTextTarget(
            text: mergedParagraph,
            cocoaFrame: unionRect,
            element: AXUIElementCreateSystemWide(),
            app: nil,
            isEditable: false,
            characterRange: nil,
            scopes: finalScopes,
            isFromOCR: true
        )
    }

    public static func applySelection(for target: HoveredTextTarget) {
        if let app = target.app, !app.isTerminated {
            app.activate(options: [])
        }
        if target.isEditable {
            AXUIElementSetAttributeValue(target.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        }
        var range = target.characterRange ?? CFRange(location: 0, length: target.text.utf16.count)
        if range.length > 0, let axVal = AXValueCreate(.cfRange, &range) {
            AXUIElementSetAttributeValue(target.element, kAXSelectedTextRangeAttribute as CFString, axVal)
        }
    }

    private static func extractParameterizedTarget(
        from element: AXUIElement,
        charIndex: Int,
        app: NSRunningApplication?,
        primaryHeight: CGFloat,
        preferredScope: TextScope
    ) -> HoveredTextTarget? {
        var targetRange: CFRange?
        var extractedText: String?
        var scopes = CapturedTextScopes(activeScope: preferredScope)

        if let fullText = readStringAttribute(kAXValueAttribute, from: element), !fullText.isEmpty {
            let ns = fullText as NSString
            if charIndex < ns.length {
                let extracted = TextScopeExtractor.extract(from: fullText, utf16Index: charIndex, preferredScope: preferredScope)
                scopes = extracted.scopes
                let chosenNSRange: NSRange?
                switch preferredScope {
                case .word: chosenNSRange = extracted.wordRange ?? extracted.sentenceRange ?? extracted.paragraphRange
                case .sentence: chosenNSRange = extracted.sentenceRange ?? extracted.paragraphRange ?? extracted.wordRange
                case .paragraph: chosenNSRange = extracted.paragraphRange ?? extracted.sentenceRange ?? extracted.wordRange
                }
                if let r = chosenNSRange, r.length > 0 {
                    let sub = ns.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !sub.isEmpty {
                        targetRange = CFRange(location: r.location, length: r.length)
                        extractedText = sub
                    }
                }
            }
        }

        if targetRange == nil {
            let idxNum = charIndex as CFNumber
            var lineNumObj: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(element, kAXLineForIndexParameterizedAttribute as CFString, idxNum, &lineNumObj) == .success,
               let lineNumObj {
                var lineRangeObj: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(element, kAXRangeForLineParameterizedAttribute as CFString, lineNumObj, &lineRangeObj) == .success,
                   let lineRangeObj {
                    var lr = CFRange(location: 0, length: 0)
                    if let lrVal = asAXValue(lineRangeObj), AXValueGetValue(lrVal, .cfRange, &lr), lr.length > 0 {
                        targetRange = lr
                        if let axRange = AXValueCreate(.cfRange, &lr) {
                            var strObj: CFTypeRef?
                            if AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, axRange, &strObj) == .success,
                               let s = strObj as? String {
                                let clean = s.trimmingCharacters(in: .whitespacesAndNewlines)
                                extractedText = clean
                                let localIdx = max(0, charIndex - lr.location)
                                scopes = TextScopeExtractor.extract(from: clean, utf16Index: localIdx, preferredScope: preferredScope).scopes
                            }
                        }
                    }
                }
            }
        }

        guard var finalRange = targetRange,
              let finalText = extractedText, !finalText.isEmpty,
              let axRangeVal = AXValueCreate(.cfRange, &finalRange) else {
            return nil
        }

        var boundsObj: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, axRangeVal, &boundsObj) == .success,
              let boundsObj else {
            return nil
        }
        var quartzBounds = CGRect.zero
        guard let bVal = asAXValue(boundsObj), AXValueGetValue(bVal, .cgRect, &quartzBounds),
              quartzBounds.width >= 8, quartzBounds.height >= 8 else {
            return nil
        }

        let cocoaFrame = GeometryMath.quartzRectToCocoa(quartzBounds, primaryScreenHeight: primaryHeight)
        return HoveredTextTarget(
            text: finalText,
            cocoaFrame: cocoaFrame,
            element: element,
            app: app,
            isEditable: isEditable(element),
            characterRange: finalRange,
            scopes: scopes,
            isFromOCR: false
        )
    }

    private static func readAnyText(from element: AXUIElement) -> String? {
        for attr in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
            if let str = readStringAttribute(attr, from: element) {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    private static func readElementQuartzFrame(_ element: AXUIElement) -> CGRect? {
        var posObj: CFTypeRef?
        var sizeObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posObj) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeObj) == .success,
              let posObj, let sizeObj else {
            return nil
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard let posVal = asAXValue(posObj), let sizeVal = asAXValue(sizeObj),
              AXValueGetValue(posVal, .cgPoint, &origin),
              AXValueGetValue(sizeVal, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    public static func readSelectedTextViaAccessibility() -> String? {
        guard let text = readViaAccessibility() else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : text
    }

    /// Reads the currently selected text from the frontmost app via Accessibility API,
    /// falling back to a temporary Cmd+C clipboard roundtrip (restoring the user's clipboard).
    public static func captureSelectedText() async -> String? {
        // Two overlapping Cmd+C roundtrips would each save the other's text as "the user's clipboard".
        if let captureTask { return await captureTask.value }
        let task = Task { @MainActor () -> String? in
            defer { captureTask = nil }
            return await performCapture()
        }
        captureTask = task
        return await task.value
    }

    private static var captureTask: Task<String?, Never>?
    private static var lateCopy: (changeCount: Int, snapshot: PasteboardSnapshot, watcher: Task<Void, Never>)?

    /// Call before writing to the clipboard on the user's behalf.
    static func forgetLateCopy() {
        lateCopy?.watcher.cancel()
        lateCopy = nil
    }

    /// Restores the clipboard now if a slow app answered the last Cmd+C after we stopped waiting.
    private static func settleLateCopy(_ pb: NSPasteboard) {
        if let lateCopy, pb.changeCount != lateCopy.changeCount {
            restorePasteboard(pb, snapshot: lateCopy.snapshot)
        }
        forgetLateCopy()
    }

    private static func watchForLateCopy(_ pb: NSPasteboard, changeCount: Int, snapshot: PasteboardSnapshot) {
        let watcher = Task { @MainActor in
            for _ in 0..<16 {
                try? await Task.sleep(nanoseconds: 50_000_000) // up to 0.8 s
                if Task.isCancelled { return }
                if pb.changeCount != changeCount { break }
            }
            settleLateCopy(pb)
        }
        lateCopy = (changeCount, snapshot, watcher)
    }

    private static func performCapture() async -> String? {
        if let axText = readViaAccessibility(), !axText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return axText
        }

        guard AXIsProcessTrusted() else {
            return nil
        }

        let pb = NSPasteboard.general
        settleLateCopy(pb)
        let snapshot = snapshotPasteboard(pb)
        let beforeCount = pb.changeCount

        sendKeyCombo(keyCode: 8, flags: .maskCommand) // Cmd+C

        for _ in 0..<24 {
            try? await Task.sleep(nanoseconds: 10_000_000) // 10ms (up to 240ms)
            if pb.changeCount != beforeCount {
                break
            }
        }

        // Nothing was copied: leave the clipboard alone, rewriting it loses lazily provided data.
        guard pb.changeCount != beforeCount else {
            watchForLateCopy(pb, changeCount: beforeCount, snapshot: snapshot)
            return nil
        }
        let copied = pb.string(forType: .string)
        restorePasteboard(pb, snapshot: snapshot)

        if let copied, !copied.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return copied
        }
        return nil
    }

    /// Inspects the UI element at `cocoaDropPoint`, preserves any existing selection,
    /// or selects & captures the text under the drop point safely (with Vision OCR fallback).
    public static func selectAndCaptureText(
        at cocoaDropPoint: CGPoint,
        preDragSelection: String?,
        preDragApp: NSRunningApplication?
    ) async -> TextDropResult {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
        let cgPoint = GeometryMath.cocoaPointToQuartz(cocoaDropPoint, primaryScreenHeight: primaryHeight)

        let cleanPreDrag = preDragSelection?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? preDragSelection : nil

        // 1. Accessibility permission check
        guard AXIsProcessTrusted() else {
            if let cleanPreDrag {
                return TextDropResult(
                    text: cleanPreDrag,
                    targetApp: preDragApp,
                    isReplaceable: false,
                    wasAlreadySelected: true,
                    status: .found
                )
            }
            return TextDropResult(
                text: nil,
                targetApp: preDragApp,
                isReplaceable: false,
                wasAlreadySelected: false,
                status: .accessibilityNotGranted
            )
        }

        // 2. Hit-test at cgPoint & wake up Chromium/Electron Accessibility
        let systemWide = AXUIElementCreateSystemWide()
        var hitObj: AXUIElement?
        let hitErr = AXUIElementCopyElementAtPosition(systemWide, Float(cgPoint.x), Float(cgPoint.y), &hitObj)
        var hitElement = (hitErr == .success) ? hitObj : nil

        var hitApp = hitElement.flatMap { runningApp(for: $0) } ?? topWindowApp(at: cgPoint)
        if let pid = hitApp?.processIdentifier {
            enableEnhancedAccessibility(for: pid)
            if hitElement == nil {
                try? await Task.sleep(nanoseconds: 25_000_000)
                var retryObj: AXUIElement?
                if AXUIElementCopyElementAtPosition(systemWide, Float(cgPoint.x), Float(cgPoint.y), &retryObj) == .success {
                    hitElement = retryObj
                    if hitApp == nil, let retryEl = hitElement {
                        hitApp = runningApp(for: retryEl)
                    }
                }
            }
        }

        let effectiveApp = hitApp ?? preDragApp

        // 3. Priority 1: Preserve existing selection
        if let hitElement,
           let sel = readSelectedText(from: hitElement),
           !sel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return TextDropResult(
                text: sel,
                targetApp: effectiveApp,
                isReplaceable: isEditable(hitElement),
                wasAlreadySelected: true,
                status: .found
            )
        }

        if hitApp == nil || hitApp?.processIdentifier == preDragApp?.processIdentifier {
            if let cleanPreDrag {
                return TextDropResult(
                    text: cleanPreDrag,
                    targetApp: preDragApp,
                    isReplaceable: true,
                    wasAlreadySelected: true,
                    status: .found
                )
            }
            if let existingCopied = await captureSelectedText(),
               !existingCopied.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let replaceable = hitElement.map { isEditable($0) } ?? true
                return TextDropResult(
                    text: existingCopied,
                    targetApp: effectiveApp,
                    isReplaceable: replaceable,
                    wasAlreadySelected: true,
                    status: .found
                )
            }
        }

        // 4. Priority 2: Unselected editable field at drop point
        if let hitElement, let editableEl = findAncestor(from: hitElement, maxDepth: 4, matching: { isEditable($0) }) {
            if let effectiveApp, !effectiveApp.isTerminated {
                effectiveApp.activate(options: [])
                try? await Task.sleep(nanoseconds: 70_000_000)
            }
            AXUIElementSetAttributeValue(editableEl, kAXFocusedAttribute as CFString, kCFBooleanTrue)

            if let val = readStringAttribute(kAXValueAttribute, from: editableEl),
               !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                selectAllRange(in: editableEl, utf16Length: val.utf16.count)
                if let verifiedSel = readSelectedText(from: editableEl),
                   !verifiedSel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return TextDropResult(
                        text: verifiedSel,
                        targetApp: effectiveApp,
                        isReplaceable: true,
                        wasAlreadySelected: false,
                        status: .found
                    )
                }
            }

            // ContentEditable / Electron fallback: click + Cmd+A + captureSelectedText
            await sendTimedClicks(at: cgPoint, count: 1)
            try? await Task.sleep(nanoseconds: 60_000_000)
            sendKeyCombo(keyCode: 0, flags: .maskCommand) // Cmd+A
            try? await Task.sleep(nanoseconds: 50_000_000)
            if let captured = await captureSelectedText(),
               !captured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextDropResult(
                    text: captured,
                    targetApp: effectiveApp,
                    isReplaceable: true,
                    wasAlreadySelected: false,
                    status: .found
                )
            }
        }

        // 5. Priority 3: Unselected static / web / chat text at drop point
        let hitRole = hitElement.flatMap { readRole(from: $0) } ?? ""
        if !nonTextInteractiveRoles.contains(hitRole) {
            if let effectiveApp, !effectiveApp.isTerminated {
                effectiveApp.activate(options: [])
                try? await Task.sleep(nanoseconds: 80_000_000)
            }

            sendMouseMove(to: cgPoint)
            try? await Task.sleep(nanoseconds: 15_000_000)

            if effectiveApp?.processIdentifier != preDragApp?.processIdentifier {
                await sendTimedClicks(at: cgPoint, count: 1)
                try? await Task.sleep(nanoseconds: 75_000_000)
            }

            await sendTimedClicks(at: cgPoint, count: 3)
            try? await Task.sleep(nanoseconds: 90_000_000)

            if let captured = await captureSelectedText(),
               !captured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let replaceable = hitElement.map { isEditable($0) } ?? false
                return TextDropResult(
                    text: captured,
                    targetApp: effectiveApp,
                    isReplaceable: replaceable,
                    wasAlreadySelected: false,
                    status: .found
                )
            }

            // AX attribute fallback (AXValue / AXDescription / AXTitle)
            if let hitElement,
               let textVal = findReadableTextAttribute(from: hitElement, maxDepth: 3) {
                return TextDropResult(
                    text: textVal,
                    targetApp: effectiveApp,
                    isReplaceable: false,
                    wasAlreadySelected: false,
                    status: .found
                )
            }
        }

        // 6. Priority 4: Local Apple Vision OCR fallback around drop point
        if CGPreflightScreenCaptureAccess(),
           let screen = NSScreen.screens.first(where: { $0.frame.contains(cocoaDropPoint) }) ?? NSScreen.main ?? NSScreen.screens.first {
            let box = CGRect(
                x: cocoaDropPoint.x - 220,
                y: cocoaDropPoint.y - 70,
                width: 440,
                height: 140
            ).intersection(screen.frame)

            if box.width >= 20, box.height >= 20,
               let region = try? await ScreenCaptureService.capture(cocoaRect: box, primaryScreenHeight: primaryHeight) {
                let ocr = region.ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !ocr.isEmpty {
                    return TextDropResult(
                        text: ocr,
                        targetApp: effectiveApp,
                        isReplaceable: false,
                        wasAlreadySelected: false,
                        status: .foundViaOCR
                    )
                }
            }
        }

        // 7. No text found
        return TextDropResult(
            text: nil,
            targetApp: effectiveApp,
            isReplaceable: false,
            wasAlreadySelected: false,
            status: .noTextAtPoint
        )
    }

    /// Replaces the current selection in `targetApp` by pasting `text` via Cmd+V.
    /// Returns false if Accessibility is not granted (in which case `text` is left on clipboard).
    @discardableResult
    public static func replaceSelectedText(with text: String, targetApp: NSRunningApplication?) async -> Bool {
        let pb = NSPasteboard.general
        settleLateCopy(pb)
        guard AXIsProcessTrusted() else {
            pb.clearContents()
            pb.setString(text, forType: .string)
            return false
        }

        let snapshot = snapshotPasteboard(pb)
        pb.clearContents()
        pb.setString(text, forType: .string)
        let expectedChangeCount = pb.changeCount

        if let targetApp, !targetApp.isTerminated {
            targetApp.activate(options: [])
            try? await Task.sleep(nanoseconds: 90_000_000) // 90ms for focus switch
        }

        sendKeyCombo(keyCode: 9, flags: .maskCommand) // Cmd+V

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            // Only restore previous clipboard if user hasn't copied something else in the meantime.
            if pb.changeCount == expectedChangeCount {
                restorePasteboard(pb, snapshot: snapshot)
            }
        }
        return true
    }

    // MARK: - Accessibility Helpers
    private static func enableEnhancedAccessibility(for pid: pid_t) {
        guard !enhancedAXPIDs.contains(pid) else { return }
        enhancedAXPIDs.insert(pid)
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    private static func topWindowApp(at cgPoint: CGPoint) -> NSRunningApplication? {
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        for info in infoList {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != selfPID,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  rect.contains(cgPoint) else {
                continue
            }
            if let app = NSRunningApplication(processIdentifier: pid),
               let bundleID = app.bundleIdentifier,
               bundleID != "com.apple.dock",
               bundleID != "com.apple.controlcenter" {
                return app
            }
        }
        return nil
    }

    private static func readViaAccessibility() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        configureTimeout(systemWide, seconds: 0.25)
        var focusedObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
              let focusedObj,
              let focusedElement = asAXUIElement(focusedObj) else {
            return nil
        }
        return readSelectedText(from: focusedElement)
    }

    private static func readSelectedText(from element: AXUIElement) -> String? {
        readStringAttribute(kAXSelectedTextAttribute, from: element)
    }

    private static func readRole(from element: AXUIElement) -> String? {
        readStringAttribute(kAXRoleAttribute, from: element)
    }

    private static func readStringAttribute(_ attr: String, from element: AXUIElement) -> String? {
        var obj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &obj) == .success,
              let str = obj as? String else {
            return nil
        }
        return str
    }

    private static func findReadableTextAttribute(from element: AXUIElement, maxDepth: Int) -> String? {
        var current: AXUIElement? = element
        for _ in 0...maxDepth {
            guard let el = current else { break }
            let role = readRole(from: el) ?? ""
            if !nonTextInteractiveRoles.contains(role) {
                for attr in [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute] {
                    if let str = readStringAttribute(attr, from: el),
                       !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return str
                    }
                }
            }
            var parentObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parentObj) == .success,
               let parentObj, let parentEl = asAXUIElement(parentObj) {
                current = parentEl
            } else {
                current = nil
            }
        }
        return nil
    }

    private static func isEditable(_ element: AXUIElement) -> Bool {
        if let role = readRole(from: element), editableRoles.contains(role) {
            return true
        }
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success,
           settable.boolValue {
            let role = readRole(from: element) ?? ""
            return !nonTextInteractiveRoles.contains(role)
        }
        return false
    }

    private static func findAncestor(
        from element: AXUIElement,
        maxDepth: Int,
        matching predicate: (AXUIElement) -> Bool
    ) -> AXUIElement? {
        var current: AXUIElement? = element
        for _ in 0...maxDepth {
            guard let el = current else { break }
            if predicate(el) { return el }
            var parentObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parentObj) == .success,
               let parentObj, let parentEl = asAXUIElement(parentObj) {
                current = parentEl
            } else {
                current = nil
            }
        }
        return nil
    }

    private static func runningApp(for element: AXUIElement) -> NSRunningApplication? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid != 0 else { return nil }
        guard pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        return NSRunningApplication(processIdentifier: pid)
    }

    private static func selectAllRange(in element: AXUIElement, utf16Length: Int) {
        guard utf16Length > 0 else { return }
        var range = CFRange(location: 0, length: utf16Length)
        if let axVal = AXValueCreate(.cfRange, &range) {
            AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, axVal)
        }
    }

    // MARK: - Event Synthesis & Pasteboard
    private static func sendKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        down?.flags = flags
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    private static func sendMouseMove(to cgPoint: CGPoint) {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: cgPoint, mouseButton: .left)
        move?.post(tap: .cghidEventTap)
    }

    private static func sendTimedClicks(at cgPoint: CGPoint, count: Int64) async {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        for state in 1...count {
            let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: cgPoint, mouseButton: .left)
            down?.setIntegerValueField(.mouseEventClickState, value: state)
            down?.post(tap: .cghidEventTap)
            try? await Task.sleep(nanoseconds: 12_000_000)

            let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: cgPoint, mouseButton: .left)
            up?.setIntegerValueField(.mouseEventClickState, value: state)
            up?.post(tap: .cghidEventTap)

            if state < count {
                try? await Task.sleep(nanoseconds: 22_000_000)
            }
        }
    }

    private static func snapshotPasteboard(_ pb: NSPasteboard) -> PasteboardSnapshot {
        let items = (pb.pasteboardItems ?? []).map { item -> [NSPasteboard.PasteboardType: Data] in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict
        }
        return PasteboardSnapshot(items: items)
    }

    private static func restorePasteboard(_ pb: NSPasteboard, snapshot: PasteboardSnapshot) {
        pb.clearContents()
        guard !snapshot.items.isEmpty else { return }
        let restored: [NSPasteboardItem] = snapshot.items.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict {
                item.setData(data, forType: type)
            }
            return item
        }
        pb.writeObjects(restored)
    }
}
