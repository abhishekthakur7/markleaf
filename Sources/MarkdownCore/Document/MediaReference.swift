public struct MediaReference: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case image, video
    }

    public let kind: Kind
    public let source: String
    public let alternativeText: String

    public init(kind: Kind, source: String, alternativeText: String) {
        self.kind = kind
        self.source = source
        self.alternativeText = alternativeText
    }
}
