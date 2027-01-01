import Foundation

public struct CodeContent: Sendable, Equatable {
    public let language: String?
    /// The code itself, without fence lines.
    public internal(set) var contentRange: NSRange

    public init(language: String?, contentRange: NSRange) {
        self.language = language
        self.contentRange = contentRange
    }
}
