// Where an actor is in its package, and whether it flies. The game saves both with the
// actor. See docs/skyrim/world/dragon-package-flight.md.

public import OpenSkyFormatsESM

/// One running step of a package.
nonisolated public struct SavedPackageStep: Equatable, Sendable {
    /// The step's place in the procedure tree.
    public let node: Int
    /// The patrol marker the actor walks to: 0 for the first one.
    public var stop: Int
    /// The patrol walks its open chain back.
    public var walksBack: Bool
    /// The actor stands and waits. A step on its way is false.
    public var isWaiting: Bool
    /// The seconds its wait has left.
    public var seconds: Float?

    public init(
        node: Int, stop: Int = 0, walksBack: Bool = false, isWaiting: Bool = false,
        seconds: Float? = nil
    ) {
        self.node = node
        self.stop = stop
        self.walksBack = walksBack
        self.isWaiting = isWaiting
        self.seconds = seconds
    }
}

/// A branch of the tree that goes on at one of its children in the next update.
nonisolated public struct SavedPackageBranch: Equatable, Sendable {
    public let node: Int
    public let child: Int

    public init(node: Int, child: Int) {
        self.node = node
        self.child = child
    }
}

/// One thing a Find step listed, or all of one form that a container or an actor holds.
nonisolated public struct SavedPackageFind: Equatable, Sendable {
    public let reference: ReferenceKey
    /// The item in the holder; nil for a thing in the world.
    public let item: FormID?
    public let count: Int
    /// The raw value of `PackageFind.Place`.
    public let place: UInt8

    public init(reference: ReferenceKey, item: FormID? = nil, count: Int, place: UInt8) {
        self.reference = reference
        self.item = item
        self.count = count
        self.place = place
    }
}

/// How far a running step is in its list of targets.
nonisolated public struct SavedPackageTarget: Equatable, Sendable {
    /// The step's place in the procedure tree.
    public let node: Int
    /// The thing the actor goes for: 0 for the first one.
    public let index: Int
    /// How many things the step took or activated.
    public let taken: Int

    public init(node: Int, index: Int, taken: Int) {
        self.node = node
        self.index = index
        self.taken = taken
    }
}

/// What the Find steps of a package found, and how far the later steps are with it.
nonisolated public struct SavedPackageFinds: Equatable, Sendable {
    /// By the package data input that holds the list.
    public let lists: [Int8: [SavedPackageFind]]
    public let targets: [SavedPackageTarget]

    public var isEmpty: Bool {
        lists.isEmpty && targets.isEmpty
    }

    public init(lists: [Int8: [SavedPackageFind]] = [:], targets: [SavedPackageTarget] = []) {
        self.lists = lists
        self.targets = targets
    }
}

nonisolated public struct SavedPackageRun: Equatable, Sendable {
    public let package: FormID
    public let steps: [SavedPackageStep]
    public let branches: [SavedPackageBranch]
    /// The failed steps that run again in the next update.
    public let retries: [Int]
    public var finds: SavedPackageFinds
    /// Nil in a save from before it was kept.
    public var tree: SavedPackageTree?
    /// Nil for an actor in a loaded cell.
    public var unloaded: SavedUnloadedRun?

    public init(
        package: FormID, steps: [SavedPackageStep], branches: [SavedPackageBranch] = [],
        retries: [Int] = [], finds: SavedPackageFinds = SavedPackageFinds()
    ) {
        self.package = package
        self.steps = steps
        self.branches = branches
        self.retries = retries
        self.finds = finds
    }
}

nonisolated public struct PackageProgressState: WorldStateComponent, Sendable {
    public var run: SavedPackageRun?
    /// True for a dragon in the air, false for one on the ground, nil for any other actor.
    public var flies: Bool?

    public static var componentKind: WorldStateComponentKind {
        .packageProgress
    }

    public init(run: SavedPackageRun?, flies: Bool? = nil) {
        self.run = run
        self.flies = flies
    }
}

nonisolated extension WorldStateComponentKind {
    public static let packageProgress = Self(
        rawValue: "packageProgress", order: 64, affectsCellBuild: false
    )
}
