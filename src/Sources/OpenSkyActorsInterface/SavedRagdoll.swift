// The bodies of a corpse while its model is not loaded, and in a save
// (docs/skyrim/physics/ragdoll.md#the-saved-pose).

public import OpenSkyWorldState

/// The bodies of one ragdoll in world space, in the order of its model.
nonisolated public struct SavedRagdoll: WorldStateComponent, Equatable, Sendable {
    public struct Body: Equatable, Sendable {
        public var position: SIMD3<Float>
        /// A quaternion: the imaginary part, then the real one.
        public var rotation: SIMD4<Float>
        /// The speeds of an awake body; nil at rest.
        public var speeds: Speeds?

        public init(position: SIMD3<Float>, rotation: SIMD4<Float>, speeds: Speeds?) {
            self.position = position
            self.rotation = rotation
            self.speeds = speeds
        }
    }

    public struct Speeds: Equatable, Sendable {
        public var linear: SIMD3<Float>
        public var angular: SIMD3<Float>

        public init(linear: SIMD3<Float>, angular: SIMD3<Float>) {
            self.linear = linear
            self.angular = angular
        }
    }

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
