import AppKit
import RitalAICore
import SwiftUI

@MainActor
public final class HotKeyRecorderViewModel: ObservableObject {
    @Published public var isRecording = false
    public var monitor: Any?
    public init() {}
}

public struct HotKeyRecorderView: View {
    @Binding var spec: HotKeySpec
    let l10n: L10n

    @ObservedObject var vm: HotKeyRecorderViewModel

    public init(spec: Binding<HotKeySpec>, l10n: L10n, vm: HotKeyRecorderViewModel) {
        self._spec = spec
        self.l10n = l10n
        self.vm = vm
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
                    .fill(vm.isRecording ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(vm.isRecording ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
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
        vm.isRecording = true
        vm.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc cancels recording
                stopRecording()
                return nil
            }
            let carbonMods = HotKeySpec.carbonModifiers(fromNSEventFlags: event.modifierFlags.rawValue)
            guard carbonMods != 0 else { return nil }

            spec = HotKeySpec(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            stopRecording()
            return nil
        }
    }

    public func stopRecording() {
        vm.isRecording = false
        if let monitor = vm.monitor {
            NSEvent.removeMonitor(monitor)
            vm.monitor = nil
        }
    }
}

extension HotKeyRecorderViewModel {
    public func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
