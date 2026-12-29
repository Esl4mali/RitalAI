import Foundation

@MainActor
public final class HistoryStore: ObservableObject {
    @Published public private(set) var items: [HistoryItem] = []

    private let maxItems = 200
    /// Long enough to run the text again when it is opened from the list.
    private let maxInputCharacters = 10_000
    private let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            let dir = appSupport.appendingPathComponent("RitalAI", isDirectory: true)
            try? FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let newURL = dir.appendingPathComponent("history.json")
            if !FileManager.default.fileExists(atPath: newURL.path) {
                for folder in ["DabtAI", "AuraAI"] {
                    let legacyURL = appSupport.appendingPathComponent(folder, isDirectory: true).appendingPathComponent("history.json")
                    if FileManager.default.fileExists(atPath: legacyURL.path) {
                        try? FileManager.default.copyItem(at: legacyURL, to: newURL)
                        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: newURL.path)
                        break
                    }
                }
            }
            self.fileURL = newURL
        }
        load()
    }

    public func add(actionTitle: String, inputText: String, outputText: String, hadImage: Bool = false) {
        let cleanOutput = outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanOutput.isEmpty else { return }

        let preview = String(inputText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxInputCharacters))
        let item = HistoryItem(
            actionTitle: actionTitle,
            inputPreview: preview,
            outputText: cleanOutput,
            hadImage: hadImage
        )
        items.insert(item, at: 0)
        if items.count > maxItems {
            items = Array(items.prefix(maxItems))
        }
        save()
    }

    public func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    public func clear() {
        items.removeAll()
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([HistoryItem].self, from: data) else {
            return
        }
        items = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let tmp = dir.appendingPathComponent(".\(fileURL.lastPathComponent).\(UUID().uuidString).tmp")
        fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600])
        if fm.fileExists(atPath: fileURL.path) {
            _ = try? fm.replaceItemAt(fileURL, withItemAt: tmp)
        } else {
            try? fm.moveItem(at: tmp, to: fileURL)
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
