import Foundation

public struct HistoryItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var actionTitle: String
    public var inputPreview: String
    public var outputText: String
    public var hadImage: Bool

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        actionTitle: String,
        inputPreview: String,
        outputText: String,
        hadImage: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.actionTitle = actionTitle
        self.inputPreview = inputPreview
        self.outputText = outputText
        self.hadImage = hadImage
    }
}
