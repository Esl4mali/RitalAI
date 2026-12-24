import Foundation

/// An action waiting for the user to choose a source. It may only resume in the popup it was started
/// in, for the same text, and after the choice made for this very request.
public struct PendingAIRequest: Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let hasImage: Bool

    public init(id: UUID = UUID(), text: String, hasImage: Bool) {
        self.id = id
        self.text = text
        self.hasImage = hasImage
    }

    public func canResume(choiceFor choiceID: UUID, text: String, hasImage: Bool, isPopupOpen: Bool) -> Bool {
        isPopupOpen && choiceID == id && text == self.text && hasImage == self.hasImage
    }
}
