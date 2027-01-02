// The bodies of a corpse while its model is not loaded, and in a save
// (docs/skyrim/physics/ragdoll.md#the-saved-pose).

public import OpenSkyGameData
public import OpenSkyWorldState

/// The bodies of one ragdoll in world space, in the order of its model.
nonisolated public struct SavedRagdoll: WorldStateComponent, Equatable, Sendable {
    public typealias Body = SavedBody
    public typealias Speeds = SavedBody.Speeds

    public var bodies: [Body]

    public static var componentKind: WorldStateComponentKind {
        .savedRagdoll
    }

    public init(bodies: [Body]) {
        self.bodies = bodies
    }
}

nonisolated extension WorldStateComponentKind {
    public static let savedRagdoll = Self(
        rawValue: "savedRagdoll", order: 77, affectsCellBuild: false
    )
}
