import OpenSkyBehavior
public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface
public import OpenSkyPhysics
import simd

/// One resident actor as the combat loop sees it.
///
/// A flat observation rather than a live handle, so the runtime cannot reach
/// past what it was given and a test can hand it a literal.
nonisolated public struct CombatActorObservation: Equatable, Sendable {
    public let key: ReferenceKey
    /// Capsule bottom, world space.
    public let feet: SIMD3<Float>
    public let capsule: PlayerCapsule
    /// The placement's heading in radians: clockwise from north, as `angleZ`.
    public let heading: Float
    /// The same direction as a yaw, counter-clockwise from +X, which the view cone
    /// and the aim of an attack read (docs/skyrim/camera/player-camera.md).
    public var yaw: Float {
        Self.heading(fromYaw: heading)
    }

    /// Turns a yaw into a heading, and a heading into a yaw: the two mirror each other.
    public static func heading(fromYaw yaw: Float) -> Float {
        .pi / 2 - yaw
    }

    /// The actor's scale, which multiplies its reach.
    public let scale: Float
    /// The race's unarmed reach before scale. Nil falls back to `fCombatDistance`.
    public var unarmedReach: Float?
    /// Whether `ActorDeathState` has latched. A dead actor is never a combat
    /// target and never attacks.
    public let isDead: Bool
    public var isSwimming = false
    /// It swims, and its race cannot draw a weapon in the water, or its graph still loads and
    /// would lose the draw.
    public var refusesDraw = false
    /// FULL name, editor ID, or key and base form, formatted only when read.
    public let label: ActorLabel

    public var name: String {
        label.text
    }

    public init(
        key: ReferenceKey,
        feet: SIMD3<Float>,
        capsule: PlayerCapsule = .standard,
        heading: Float = 0,
        scale: Float = 1,
        isDead: Bool = false,
        name: String = "—"
    ) {
        self.key = key
        self.feet = feet
        self.capsule = capsule
        self.heading = heading
        self.scale = scale
        self.isDead = isDead
        label = ActorLabel(name)
    }

    public init(
        key: ReferenceKey,
        feet: SIMD3<Float>,
        heading: Float,
        scale: Float,
        isDead: Bool,
        label: ActorLabel
    ) {
        self.key = key
        self.feet = feet
        capsule = .standard
        self.heading = heading
        self.scale = scale
        self.isDead = isDead
        self.label = label
    }
}
