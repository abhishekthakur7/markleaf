import Foundation

public struct CodeContent: Sendable, Equatable {
    public let language: String?
    /// The code itself, without fence lines.
    public internal(set) var contentRange: NSRange
    /// Where a quote or list item takes only part of a tab, how many columns of it are left to the code,
    /// by where its line starts, counted from the start of the block.
    public internal(set) var splitTabColumns: [Int: Int] = [:]

    public init(language: String?, contentRange: NSRange) {
        self.language = language
        self.contentRange = contentRange
    }
}
