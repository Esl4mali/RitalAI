import Carbon
import Foundation
import RitalAICore

@MainActor
public final class HotKeyManager {
    public enum HotKeyID: UInt32 {
        case quickPanel = 1
        case screenCapture = 2
    }

    public struct RegistrationResult: Equatable, Sendable {
        public let quickPanelRegistered: Bool
        public let screenCaptureRegistered: Bool
        public var allSucceeded: Bool { quickPanelRegistered && screenCaptureRegistered }
    }

    nonisolated(unsafe) private var eventHandlerRef: EventHandlerRef?
    nonisolated(unsafe) private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]

    public var onQuickPanelTriggered: (() -> Void)?
    public var onScreenCaptureTriggered: (() -> Void)?

    public init() {
        installEventHandler()
    }

    deinit {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    @discardableResult
    public func register(quickPanel: HotKeySpec, screenCapture: HotKeySpec) -> RegistrationResult {
        unregisterAll()
        let quickOK = registerHotKey(id: .quickPanel, spec: quickPanel)
        let captureOK = registerHotKey(id: .screenCapture, spec: screenCapture)
        return RegistrationResult(quickPanelRegistered: quickOK, screenCaptureRegistered: captureOK)
    }

    private func unregisterAll() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func registerHotKey(id: HotKeyID, spec: HotKeySpec) -> Bool {
        let hotKeyID = EventHotKeyID(signature: OSType(0x41555241), id: id.rawValue) // 'AURA'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            spec.keyCode,
            spec.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs[id.rawValue] = ref
            return true
        }
        return false
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, userData -> OSStatus in
            guard let event, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard err == noErr else { return noErr }
            let rawID = hotKeyID.id
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor [weak manager] in
                manager?.handleTriggered(rawID: rawID)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
    }

    private func handleTriggered(rawID: UInt32) {
        switch HotKeyID(rawValue: rawID) {
        case .quickPanel:
            onQuickPanelTriggered?()
        case .screenCapture:
            onScreenCaptureTriggered?()
        case .none:
            break
        }
    }
}
