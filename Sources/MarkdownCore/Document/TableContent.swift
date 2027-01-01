public struct TableContent: Sendable, Equatable {
    public enum Alignment: Sendable, Equatable {
        case leading, center, trailing
    }

    /// Cells are plain text as a browser would show it, with a newline wherever one is to break. An
    /// empty one has no line at all, so a row of them is nothing but its padding.
    public let header: [String]
    public let rows: [[String]]
    public let alignments: [Alignment]

    public init(header: [String], rows: [[String]], alignments: [Alignment]) {
        self.header = header
        self.rows = rows
        self.alignments = alignments
    }
}
