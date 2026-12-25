// What a Find procedure puts in its object list
// (docs/skyrim/ai/find-procedure.md#the-order-of-the-list).

public import OpenSkyFormatsESM

/// One thing in the world, or all of one form that a container or an actor holds.
nonisolated public struct PackageFind: Equatable, Sendable {
    /// Where the thing is for the actor that looks. A save keeps the raw values.
    public enum Place: UInt8, Equatable, Sendable, CaseIterable {
        case ownInventory
        /// In the world, and the actor may take it.
        case free
        /// In a dead actor, or in a container the actor may use.
        case openHolder
        /// In the world, and someone else owns it.
        case owned
        /// On a living actor that does not wear it.
        case carried
        /// In a container of a faction the actor does not belong to.
        case closedContainer
        /// On a living actor that wears it.
        case worn

        /// The list is sorted by this number first.
        public var rank: Int {
            switch self {
            case .ownInventory: 0
            case .free: 1
            case .openHolder: 2
            case .owned: 3
            case .carried, .closedContainer: 4
            case .worn: 5
            }
        }
    }

    /// The thing itself, or its holder.
    public let reference: ReferenceKey
    /// The item in the holder; nil for a thing in the world.
    public var item: FormID?
    public var count: Int
    public var place: Place

    public init(
        reference: ReferenceKey, item: FormID? = nil, count: Int = 1, place: Place = .free
    ) {
        self.reference = reference
        self.item = item
        self.count = count
        self.place = place
    }
}
