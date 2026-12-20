// The 3D book's state, for `state menu`. See docs/skyrim/ui/books.md#the-3d-book.

/// What the 3D book is doing.
nonisolated public struct BookModelReadout: Equatable, Sendable {
    public enum Phase: String, Equatable, Sendable {
        case loading, opening, open, closing, failed
    }

    public var modelPath: String
    public var phase: Phase
    public var isNote: Bool
    public var isFlipping: Bool
    /// The page target the renderer drew last.
    public var lastPageDrawn: Int?
    /// Skinned bones the graph's last pose moved; 0 leaves the book in its bind pose.
    public var posedBones = 0
    /// The behaviour graph's active state, such as `BookOpened`.
    public var graphState: String?
    public var failure: String?

    public init(
        modelPath: String, phase: Phase, isNote: Bool, isFlipping: Bool,
        lastPageDrawn: Int? = nil, failure: String? = nil
    ) {
        self.modelPath = modelPath
        self.phase = phase
        self.isNote = isNote
        self.isFlipping = isFlipping
        self.lastPageDrawn = lastPageDrawn
        self.failure = failure
    }
}
