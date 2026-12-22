import RitalAICore
import Carbon
import Foundation

@MainActor
public final class HotKeyManager {
    public enum HotKeyID: UInt32 {
        case quickPanel = 1
        case screenCapture = 2
    }

    private static weak var sharedInstance: HotKeyManager?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]

    public var onQuickPanelTriggered: (() -> Void)?
    public var onScreenCaptureTriggered: (() -> Void)?

    public init() {
        HotKeyManager.sharedInstance = self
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

    public func register(quickPanel: HotKeySpec, screenCapture: HotKeySpec) {
        unregisterAll()
        registerHotKey(id: .quickPanel, spec: quickPanel)
        registerHotKey(id: .screenCapture, spec: screenCapture)
    }

    private func unregisterAll() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func registerHotKey(id: HotKeyID, spec: HotKeySpec) {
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
        }
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ -> OSStatus in
            guard let event else { return noErr }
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
            Task { @MainActor in
                HotKeyManager.sharedInstance?.handleTriggered(rawID: rawID)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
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
