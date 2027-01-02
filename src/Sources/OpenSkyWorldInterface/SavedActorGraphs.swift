// The behaviour graphs of a loaded actor in a save
// (docs/skyrim/animation/idle-runtime.md#what-a-save-keeps).

public import OpenSkyBehavior
public import OpenSkyWorldState

/// The motion a graph last heard about, so that the first change after a load reaches it.
nonisolated public struct SavedGraphMotion: OptionSet, Equatable, Sendable {
    public static let moving = Self(rawValue: 1 << 0)
    public static let sprinting = Self(rawValue: 1 << 1)
    public static let sneaking = Self(rawValue: 1 << 2)
    public static let combatStance = Self(rawValue: 1 << 3)
    public static let swimming = Self(rawValue: 1 << 4)
    public static let inAir = Self(rawValue: 1 << 5)

    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

nonisolated public struct SavedActorGraphs: WorldStateComponent, Equatable, Sendable {
    /// The behaviour project, lowercased. Graphs of another project are not put back.
    public let project: String
    /// One graph, or the player's third-person and first-person ones.
    public let graphs: [BehaviorSavedGraph]
    public let motion: SavedGraphMotion

    public static var componentKind: WorldStateComponentKind {
        .savedActorGraphs
    }

    public init(project: String, graphs: [BehaviorSavedGraph], motion: SavedGraphMotion) {
        self.project = project.lowercased()
        self.graphs = graphs
        self.motion = motion
    }

    /// The saved graphs, when an actor with this project and number of graphs may take them.
    public func graphs(for project: String, count: Int) -> [BehaviorSavedGraph]? {
        self.project == project.lowercased() && graphs.count == count ? graphs : nil
    }
}

nonisolated extension WorldStateComponentKind {
    static let savedActorGraphs = Self(
        rawValue: "savedActorGraphs", order: 78, affectsCellBuild: false
    )
}

nonisolated extension ActorGraphMotion {
    public var saved: SavedGraphMotion {
        var saved: SavedGraphMotion = []
        if isMoving { saved.insert(.moving) }
        if isSprinting { saved.insert(.sprinting) }
        if isSneaking { saved.insert(.sneaking) }
        if isInCombatStance { saved.insert(.combatStance) }
        return saved
    }

    public init(_ saved: SavedGraphMotion) {
        self.init(
            isMoving: saved.contains(.moving), isSprinting: saved.contains(.sprinting),
            isSneaking: saved.contains(.sneaking), isInCombatStance: saved.contains(.combatStance)
        )
    }
}

nonisolated extension ActorFooting {
    public var saved: SavedGraphMotion {
        var saved: SavedGraphMotion = []
        if isSwimming { saved.insert(.swimming) }
        if isInAir { saved.insert(.inAir) }
        return saved
    }

    public init(_ saved: SavedGraphMotion) {
        self.init(isSwimming: saved.contains(.swimming), isInAir: saved.contains(.inAir))
    }
}
