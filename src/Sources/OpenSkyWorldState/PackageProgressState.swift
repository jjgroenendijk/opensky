// Where a loaded actor is in its package, and whether it flies. The game saves both with the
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

nonisolated public struct SavedPackageRun: Equatable, Sendable {
    public let package: FormID
    public let steps: [SavedPackageStep]
    public let branches: [SavedPackageBranch]
    /// The failed steps that run again in the next update.
    public let retries: [Int]

    public init(
        package: FormID, steps: [SavedPackageStep], branches: [SavedPackageBranch] = [],
        retries: [Int] = []
    ) {
        self.package = package
        self.steps = steps
        self.branches = branches
        self.retries = retries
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
