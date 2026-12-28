import AppKit
import RitalAICore
import SwiftUI

/// Speak instead of typing, through macOS Dictation, so the app asks for no microphone permission.
/// `focus` puts the cursor in the field the words belong to.
struct VoiceButton: View {
    let l10n: L10n
    let tint: Color
    var size: CGFloat = 30
    let focus: () -> Void

    var body: some View {
        Button {
            focus()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 150_000_000)
                // Focusing selects everything; the words go after what is already typed.
                if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
                    editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
                }
                NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
            }
        } label: {
            LucideIcon(icon: .mic, size: size * 0.55, color: tint)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(l10n.text("اتكلم", "Speak"))
        .accessibilityLabel(l10n.text("اتكلم", "Speak"))
    }
}
