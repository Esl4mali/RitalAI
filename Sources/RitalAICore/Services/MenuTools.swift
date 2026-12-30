import Foundation

/// Where a tool of the menu is shown.
public enum ToolPlace: CaseIterable, Sendable {
    case menu, more, hidden
}

/// A built-in tool of the menu. The user's own prompts are tools too, under their own ids.
public enum MenuItem: String, CaseIterable, Sendable {
    case translate, improve, understand, reply, ask, lookup, visual, edit, fullPanel

    public static let limit = 5
    public static let defaults = ["translate", "understand", "reply", "ask"]
    /// Up to 2.0.2; a saved copy of it was never picked by the user.
    static let oldDefaults = ["translate", "improve", "understand", "reply", "ask"]

    public var choices: [String] {
        switch self {
        case .improve: return ["fixGrammar", "rewrite", "shorter", "expand", "tone"]
        case .understand: return ["explain", "summarize", "bullets"]
        case .lookup: return ["dictionary", "wikipedia", "webSearch"]
        default: return []
        }
    }

    static func restored(from saved: [String]) -> [String] {
        if saved == oldDefaults { return defaults }
        var items: [String] = []
        for raw in saved {
            // Up to 2.1.0 these two were tools of their own; now each is a choice inside another.
            let item = raw == "summarize" ? "understand" : raw == "fix" ? "improve" : raw
            if !items.contains(item) { items.append(item) }
        }
        return Array(items.prefix(limit))
    }
}

public extension SettingsStore {
    /// The name a tool's own settings are saved under; the full panel shares them.
    private func key(_ id: String) -> String {
        id == MenuItem.reply.rawValue ? WritingAction.smartReply.rawValue : id
    }

    private func service(_ id: String) -> WritingAction? {
        WritingAction(rawValue: key(id)).flatMap { WritingAction.customizableServices.contains($0) ? $0 : nil }
    }

    private func lookup(_ id: String) -> BuiltInExtensionID? {
        MenuItem.lookup.choices.contains(id) ? BuiltInExtensionID(rawValue: id) : nil
    }

    func choices(of id: String) -> [String] { MenuItem(rawValue: id)?.choices ?? [] }

    func hasInstruction(_ id: String) -> Bool { service(id) != nil || id == "shorter" || id == "bullets" }

    func customPrompt(_ id: String) -> CustomPrompt? { customPrompts.first { $0.id.uuidString == id } }

    func ownTitle(_ id: String) -> String { customPrompt(id)?.title ?? customServiceTitles[key(id)] ?? "" }

    func ownInstruction(_ id: String) -> String { customPrompt(id)?.instruction ?? customServicePrompts[key(id)] ?? "" }

    func toolTitle(_ id: String) -> String {
        let own = ownTitle(id).trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? l10n.toolName(id) : own
    }

    func isOff(_ id: String) -> Bool {
        if let service = service(id) { return disabledServices.contains(service) }
        if let lookup = lookup(id) { return !isBuiltInExtensionEnabled(lookup) }
        return hiddenTools.contains(id)
    }

    private func setOff(_ id: String, _ off: Bool) {
        if let service = service(id) {
            disabledServices = disabledServices.filter { $0 != service } + (off ? [service] : [])
        } else if let lookup = lookup(id) {
            setBuiltInExtension(lookup, enabled: !off)
        } else {
            hiddenTools = hiddenTools.filter { $0 != id } + (off ? [id] : [])
        }
    }

    /// Every tool in the user's order; new ones come last.
    var toolIDs: [String] {
        let known = MenuItem.allCases.map(\.rawValue) + customPrompts.map(\.id.uuidString)
        var seen = Set<String>()
        return (toolOrder + menuItems + known).filter { known.contains($0) && seen.insert($0).inserted }
    }

    func place(of id: String) -> ToolPlace {
        if isOff(id) { return .hidden }
        return menuItems.contains(id) ? .menu : .more
    }

    func tools(in place: ToolPlace) -> [String] { toolIDs.filter { self.place(of: $0) == place } }

    func visibleChoices(of id: String) -> [String] { choices(of: id).filter { !isOff($0) } }

    /// What the menu draws: a tool with nothing left inside is not worth a tile.
    func shownTools(in place: ToolPlace) -> [String] {
        tools(in: place).filter { choices(of: $0).isEmpty || !visibleChoices(of: $0).isEmpty }
    }

    /// The full panel leaves out what is hidden here, by itself or with the tool that holds it.
    func isShown(_ id: String) -> Bool {
        !isOff(id) && !MenuItem.allCases.contains { $0.choices.contains(id) && isOff($0.rawValue) }
    }

    func setPlace(_ id: String, _ place: ToolPlace) {
        if place == .menu, self.place(of: id) != .menu, tools(in: .menu).count >= MenuItem.limit { return }
        setOff(id, place == .hidden)
        menuItems = menuItems.filter { $0 != id } + (place == .menu ? [id] : [])
    }

    /// One step up (-1) or down (1) among the tools of the same place.
    func moveTool(_ id: String, by step: Int) {
        let group = tools(in: place(of: id))
        guard let index = group.firstIndex(of: id), group.indices.contains(index + step) else { return }
        let other = group[index + step]
        let order = toolIDs.map { $0 == id ? other : $0 == other ? id : $0 }
        var services: [WritingAction] = []
        for action in order.flatMap({ [$0] + choices(of: $0) }).compactMap(service) + serviceOrder where !services.contains(action) {
            services.append(action)
        }
        toolOrder = order
        serviceOrder = services
    }

    /// The last choice of a tool stays; hide the tool itself instead.
    func setChoice(_ choice: String, of tool: String, on: Bool) {
        if !on, visibleChoices(of: tool).allSatisfy({ $0 == choice }) { return }
        setOff(choice, !on)
    }

    func editTool(_ id: String, title: String, instruction: String) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = customPrompts.firstIndex(where: { $0.id.uuidString == id }) {
            guard !name.isEmpty, !text.isEmpty else { return }
            var prompt = customPrompts[index]
            prompt.title = name
            prompt.instruction = text
            customPrompts[index] = prompt
            return
        }
        customServiceTitles[key(id)] = name.isEmpty ? nil : name
        if hasInstruction(id) { customServicePrompts[key(id)] = text.isEmpty ? nil : text }
    }

    func deleteTool(_ id: String) {
        customPrompts.removeAll { $0.id.uuidString == id }
        menuItems.removeAll { $0 == id }
        toolOrder.removeAll { $0 == id }
        hiddenTools.removeAll { $0 == id }
    }

    /// Back to how the app came. The user's own tools stay, under "More".
    func resetTools() {
        menuItems = MenuItem.defaults
        toolOrder = []
        hiddenTools = []
        serviceOrder = WritingAction.customizableServices
        disabledServices = []
        MenuItem.lookup.choices.forEach { setOff($0, false) }
        customServiceTitles = [:]
        customServicePrompts = [:]
    }
}
