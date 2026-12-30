import RitalAICore
import SwiftUI

/// Every tool of the menu in one list: its place, order, name, instruction and what is inside it.
struct ToolsEditor: View {
    @ObservedObject var settings: SettingsStore

    @State private var open = ""
    /// The tool or choice whose name is being edited, and the drafts.
    @State private var editing = ""
    @State private var name = ""
    @State private var text = ""
    @State private var askReset = false

    private static let newTool = "+"
    private var l10n: L10n { settings.l10n }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ToolPlace.allCases, id: \.self) { place in
                let tools = settings.tools(in: place)
                if !tools.isEmpty {
                    Text(caption(place, count: tools.count))
                        .font(.system(size: 12))
                        .foregroundStyle(AppColors.textSecondary)
                    group {
                        ForEach(tools, id: \.self) { id in
                            fold(id, settings.toolTitle(id)) { details(id, first: id == tools.first, last: id == tools.last) }
                            if id != tools.last { divider }
                        }
                    }
                }
            }
            group {
                fold(Self.newTool, l10n.text("أداة جديدة", "New tool")) {
                    fields(Self.newTool, save: l10n.add) {
                        settings.customPrompts.append(CustomPrompt(title: trimmed(name), instruction: trimmed(text)))
                        toggle("")
                    }
                }
                divider
                Button {
                    if askReset { settings.resetTools() }
                    askReset.toggle()
                } label: {
                    Text(askReset
                        ? l10n.text("اضغط مرة أخرى للتأكيد. أدواتك الخاصة لن تُحذف.", "Press again to confirm. Your own tools stay.")
                        : l10n.text("إرجاع الأدوات إلى الوضع الأصلي", "Reset tools to the original"))
                        .font(.system(size: 14))
                        .foregroundStyle(askReset ? Color.red : AppColors.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func caption(_ place: ToolPlace, count: Int) -> String {
        switch place {
        case .menu: return l10n.text("في القائمة (\(count) من \(MenuItem.limit))", "In the menu (\(count) of \(MenuItem.limit))")
        case .more: return l10n.text("تحت «المزيد»", "Under More")
        case .hidden: return l10n.text("مخفية", "Hidden")
        }
    }

    private func toggle(_ id: String) {
        open = open == id ? "" : id
        editing = ""
        name = ""
        text = ""
        askReset = false
    }

    private func edit(_ id: String) {
        guard editing != id else {
            editing = ""
            return
        }
        editing = id
        name = settings.ownTitle(id)
        text = settings.ownInstruction(id)
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppColors.surface))
    }

    private var divider: some View { AppColors.border.frame(height: 1) }

    @ViewBuilder
    private func fold<Content: View>(_ id: String, _ label: String, @ViewBuilder content: () -> Content) -> some View {
        Button { toggle(id) } label: {
            HStack {
                Text(label).font(.system(size: 14)).lineLimit(1)
                Spacer()
                LucideIcon(icon: .chevronDown, size: 16, color: AppColors.textSecondary)
                    .rotationEffect(.degrees(open == id ? 180 : 0))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        if open == id { content() }
    }

    @ViewBuilder
    private func details(_ id: String, first: Bool, last: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: Binding(get: { settings.place(of: id) }, set: { settings.setPlace(id, $0) })) {
                Text(l10n.text("القائمة", "Menu")).tag(ToolPlace.menu)
                Text(l10n.moreActions).tag(ToolPlace.more)
                Text(l10n.text("مخفية", "Hidden")).tag(ToolPlace.hidden)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .accessibilityLabel(settings.toolTitle(id))

            if settings.place(of: id) != .menu && settings.tools(in: .menu).count >= MenuItem.limit {
                Text(l10n.text("القائمة ممتلئة. انقل أداة منها أولًا.", "The menu is full. Move a tool out of it first."))
                    .font(.system(size: 11))
                    .foregroundStyle(AppColors.textSecondary)
            }

            HStack(spacing: 8) {
                Button { settings.moveTool(id, by: -1) } label: { Image(systemName: "chevron.up") }
                    .disabled(first)
                    .accessibilityLabel(l10n.moveUp)
                Button { settings.moveTool(id, by: 1) } label: { Image(systemName: "chevron.down") }
                    .disabled(last)
                    .accessibilityLabel(l10n.moveDown)
                Button(l10n.edit) { edit(id) }
                if settings.customPrompt(id) != nil {
                    Button(l10n.delete, role: .destructive) {
                        toggle("")
                        settings.deleteTool(id)
                    }
                }
                Spacer()
            }
            .buttonStyle(.bordered)

            if editing == id { editor(id) }

            ForEach(settings.choices(of: id), id: \.self) { choice in
                HStack(spacing: 10) {
                    Button { edit(choice) } label: { Image(systemName: "pencil") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("\(l10n.edit): \(settings.toolTitle(choice))")
                    Text(settings.toolTitle(choice)).font(.system(size: 13))
                    Spacer()
                    Toggle(settings.toolTitle(choice), isOn: Binding(
                        get: { !settings.isOff(choice) },
                        set: { settings.setChoice(choice, of: id, on: $0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                if editing == choice { editor(choice) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private func editor(_ id: String) -> some View {
        fields(id, save: l10n.saveChanges) {
            settings.editTool(id, title: name, instruction: text)
            editing = ""
        }
    }

    private func fields(_ id: String, save: String, onSave: @escaping () -> Void) -> some View {
        let own = id == Self.newTool || settings.customPrompt(id) != nil
        return VStack(alignment: .leading, spacing: 8) {
            TextField(own ? l10n.text("اسم الأداة", "Tool name") : l10n.toolName(id), text: $name)
                .textFieldStyle(.roundedBorder)
                .voiceField(l10n)
            if own || settings.hasInstruction(id) {
                TextField(
                    own
                        ? l10n.text("ماذا تفعل بالنص؟", "What should it do with the text?")
                        : l10n.text("تعليمات خاصة بك (اختياري)", "Your own instruction (optional)"),
                    text: $text
                )
                .textFieldStyle(.roundedBorder)
                .voiceField(l10n)
            }
            Button(save, action: onSave)
                .buttonStyle(AccentButtonStyle())
                .disabled(own && (trimmed(name).isEmpty || trimmed(text).isEmpty))
        }
        .padding(.horizontal, id == Self.newTool ? 16 : 0)
        .padding(.bottom, id == Self.newTool ? 12 : 0)
    }
}
