// The parts of an object while its cell is not loaded, and in a save.

public import OpenSkyGameData

/// The bodies of an object with several, in the order of its parts
/// (docs/skyrim/physics/objects-with-several-bodies.md#what-a-save-keeps).
nonisolated public struct SavedObjectBodies: WorldStateComponent, Equatable, Sendable {
    public var bodies: [SavedBody]

    public static var componentKind: WorldStateComponentKind {
        .savedObjectBodies
    }

    public init(bodies: [SavedBody]) {
        self.bodies = bodies
    }
}

nonisolated extension WorldStateComponentKind {
    public static let savedObjectBodies = Self(
        rawValue: "savedObjectBodies", order: 80, affectsCellBuild: false
    )
}
