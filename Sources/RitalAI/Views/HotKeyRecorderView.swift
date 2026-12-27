import AppKit
import Carbon
import RitalAICore
import SwiftUI

@MainActor
public final class HotKeyRecorderViewModel: ObservableObject {
    @Published public var isRecording = false
    @Published public var registrationConflict = false
    public var monitor: Any?
    private weak static var activeRecorder: HotKeyRecorderViewModel?

    public init() {}

    func beginExclusiveRecording() {
        if let current = Self.activeRecorder, current !== self {
            current.stopRecording()
        }
        Self.activeRecorder = self
        isRecording = true
    }

    public func stopRecording() {
        isRecording = false
        if Self.activeRecorder === self {
            Self.activeRecorder = nil
        }
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

public struct HotKeyRecorderView: View {
    @Binding var spec: HotKeySpec
    let l10n: L10n
    var accessibilityTitle: String? = nil

    @ObservedObject var vm: HotKeyRecorderViewModel

    public init(
        spec: Binding<HotKeySpec>,
        l10n: L10n,
        vm: HotKeyRecorderViewModel,
        accessibilityTitle: String? = nil
    ) {
        self._spec = spec
        self.l10n = l10n
        self.vm = vm
        self.accessibilityTitle = accessibilityTitle
    }

    public var body: some View {
        Button {
            toggleRecording()
        } label: {
            HStack(spacing: 6) {
                if vm.isRecording {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 7, height: 7)
                    Text(l10n.pressNewShortcut)
                        .font(.system(size: 12, weight: .medium))
                } else {
                    Text(spec.displayString)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(l10n.clickToRecord)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(
                        vm.registrationConflict
                            ? Color.orange.opacity(0.16)
                            : (vm.isRecording ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(
                        vm.registrationConflict
                            ? Color.orange
                            : (vm.isRecording ? Color.accentColor : Color.primary.opacity(0.18)),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle ?? spec.displayString)
        .accessibilityValue(vm.isRecording ? l10n.pressNewShortcut : spec.displayString)
        .accessibilityHint(l10n.clickToRecord)
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleRecording() {
        if vm.isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        vm.beginExclusiveRecording()
        vm.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc cancels recording
                stopRecording()
                return nil
            }
            let carbonMods = HotKeySpec.carbonModifiers(fromNSEventFlags: event.modifierFlags.rawValue)
            guard carbonMods != 0 else { return nil }

            let next = HotKeySpec(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            if next != spec {
                vm.registrationConflict = Self.isHotKeyBusyInSystem(next)
            } else {
                vm.registrationConflict = false
            }
            spec = next
            stopRecording()
            return nil
        }
    }

    private static func isHotKeyBusyInSystem(_ spec: HotKeySpec) -> Bool {
        let probeID = EventHotKeyID(signature: OSType(0x52544C50), id: 99) // 'RTLP'
        var probeRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            spec.keyCode,
            spec.carbonModifiers,
            probeID,
            GetApplicationEventTarget(),
            0,
            &probeRef
        )
        if status == noErr, let probeRef {
            UnregisterEventHotKey(probeRef)
            return false
        }
        return true
    }

    public func stopRecording() {
        vm.stopRecording()
    }
}
