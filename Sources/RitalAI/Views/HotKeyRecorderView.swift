import AppKit
import Carbon
import RitalAICore
import SwiftUI

@MainActor
public final class HotKeyRecorderViewModel: ObservableObject {
    @Published public var isRecording = false
    @Published public var registrationConflict = false
    @Published public var conflictDisplayString: String?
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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

    private var conflictMessage: String {
        if let attempted = vm.conflictDisplayString, !attempted.isEmpty {
            return l10n.lang == .arabic
                ? "\(attempted) محجوز من النظام — تم الاحتفاظ بالاختصار السابق"
                : "\(attempted) is busy — kept previous shortcut"
        }
        return l10n.lang == .arabic
            ? "هذا الاختصار محجوز من النظام — اختر اختصاراً آخر"
            : "Shortcut is busy in the system — choose another"
    }

    public var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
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
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            vm.registrationConflict
                                ? Color.orange.opacity(0.16)
                                : (vm.isRecording ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.08))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            vm.registrationConflict
                                ? Color.orange
                                : (vm.isRecording ? Color.accentColor : Color.primary.opacity(0.22)),
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityTitle ?? spec.displayString)
            .accessibilityValue(
                vm.isRecording
                    ? l10n.pressNewShortcut
                    : (vm.registrationConflict ? "\(spec.displayString) — \(conflictMessage)" : spec.displayString)
            )
            .accessibilityHint(l10n.clickToRecord)

            if vm.registrationConflict {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                    Text(conflictMessage)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(2)
                }
                .foregroundStyle(.orange)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(AuraMotion.morph(AuraMotion.press, reduceMotion: reduceMotion), value: vm.isRecording)
        .animation(AuraMotion.morph(AuraMotion.surface, reduceMotion: reduceMotion), value: vm.registrationConflict)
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
                let isBusy = Self.isHotKeyBusyInSystem(next)
                vm.registrationConflict = isBusy
                if isBusy {
                    vm.conflictDisplayString = next.displayString
                    stopRecording()
                    return nil
                }
            }
            vm.registrationConflict = false
            vm.conflictDisplayString = nil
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
