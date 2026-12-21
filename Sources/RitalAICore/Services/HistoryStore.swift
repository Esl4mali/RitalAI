import Foundation

@MainActor
public final class HistoryStore: ObservableObject {
    @Published public private(set) var items: [HistoryItem] = []

    private let maxItems = 30
    private let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            let dir = appSupport.appendingPathComponent("RitalAI", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let newURL = dir.appendingPathComponent("history.json")
            if !FileManager.default.fileExists(atPath: newURL.path) {
                for folder in ["DabtAI", "AuraAI"] {
                    let legacyURL = appSupport.appendingPathComponent(folder, isDirectory: true).appendingPathComponent("history.json")
                    if FileManager.default.fileExists(atPath: legacyURL.path) {
                        try? FileManager.default.copyItem(at: legacyURL, to: newURL)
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

        let preview = String(inputText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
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
        try? data.write(to: fileURL, options: .atomic)
    }
}
