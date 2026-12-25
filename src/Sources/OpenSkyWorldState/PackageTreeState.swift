// What a save keeps of the procedure tree of a package besides its running steps, and of the
// sandboxes in it (docs/skyrim/ai/package-steps.md#a-save).

public import OpenSkyFormatsESM

nonisolated public struct SavedPackageTree: Equatable, Sendable {
    /// The number of nodes. A tree of another size does not fit.
    public let nodeCount: Int
    /// A step completed the package.
    public var isCompleted = false
    /// The tree is over, and at most its last step runs.
    public var hasEnded = false
    /// The present child of each Sequence, by node.
    public var cursors: [Int: Int] = [:]
    /// The children that run, by Simultaneous branch.
    public var live: [Int: [Int]] = [:]
    /// The children that ran since the last shuffle, by Random branch.
    public var drawn: [Int: [Int]] = [:]
    /// The steps that succeeded and stay, and those of them that are done for now.
    public var kept: [Int] = []
    public var done: [Int] = []
    /// The steps that wait behind a finished one, and the children that never ran.
    public var held: [SavedPackageStep] = []
    public var unentered: [Int] = []
    public var barrages: [SavedPackageBarrage] = []
    public var sandboxes: [SavedPackageSandbox] = []

    public init(nodeCount: Int) {
        self.nodeCount = nodeCount
    }
}

/// How many barrages a UseWeapon did, and the attacks left in the present one.
nonisolated public struct SavedPackageBarrage: Equatable, Sendable {
    public let node: Int
    public let done: Int
    public let attacksLeft: Int

    public init(node: Int, done: Int, attacksLeft: Int) {
        self.node = node
        self.done = done
        self.attacksLeft = attacksLeft
    }
}

/// A running sandbox. An activity is the raw value of its case.
nonisolated public struct SavedPackageSandbox: Equatable, Sendable {
    public struct Seat: Equatable, Sendable {
        public let furniture: ReferenceKey
        public let index: Int
        public let animation: UInt16
        public let isSpecial: Bool

        public init(
            furniture: ReferenceKey, index: Int, animation: UInt16, isSpecial: Bool = false
        ) {
            self.furniture = furniture
            self.index = index
            self.animation = animation
            self.isSpecial = isSpecial
        }
    }

    public struct Marker: Equatable, Sendable {
        public let reference: ReferenceKey
        public let point: SIMD3<Float>

        public init(reference: ReferenceKey, point: SIMD3<Float>) {
            self.reference = reference
            self.point = point
        }
    }

    /// One entry of the list the actor picks from.
    public enum Entry: Equatable, Sendable {
        case seat(Seat)
        case marker(Marker)
    }

    /// A meal or a night, in game hours since the calendar's start.
    public struct Slot: Equatable, Sendable {
        public let start: Double
        public let end: Double

        public init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }
    }

    /// What the actor does, or walks to.
    public struct Activity: Equatable, Sendable {
        /// Nil on the walk to a seat or a marker.
        public var name: String?
        /// The rolled length and the rest of it, in game hours.
        public var length: Float = 0
        public var hoursLeft: Float = 0
        public var seat: Seat?
        /// What the actor does on the seat.
        public var seatUse: String?
        public var marker: Marker?

        public init(name: String?) {
            self.name = name
        }
    }

    public let node: Int
    public var activity: Activity?
    public var list: [Entry] = []
    /// The real seconds the list may still serve.
    public var listSeconds: Float = 0
    /// The objects of the list that have no weight.
    public var usedUp: [ReferenceKey] = []
    /// The weight of each activity that has one of its own.
    public var weights: [String: Int] = [:]
    /// The game hour of the last count.
    public var hours: Double?
    public var slotDay: Int?
    public var meals: [Slot] = []
    public var nights: [Slot] = []
    public var servedSlot: Double?

    public init(node: Int) {
        self.node = node
    }
}
