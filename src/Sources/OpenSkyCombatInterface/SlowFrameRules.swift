public import OpenSkyFormatsESM

/// What a slow frame leaves out of a hit
/// (docs/skyrim/formats/body-parts.md#blood-on-a-slow-frame).
nonisolated public struct SlowFrameRules: Equatable, Sendable {
    /// A struck actor, as these rules read it. The player has no camera distance.
    public struct Target: Equatable, Sendable {
        /// From the camera to the nearest point of the actor's bounds.
        public var cameraDistance: Float?
        public var isDead: Bool

        public init(cameraDistance: Float? = nil, isDead: Bool = false) {
            self.cameraDistance = cameraDistance
            self.isDead = isDead
        }

        var isFar: Bool {
            cameraDistance.map { $0 > SlowFrameRules.farDistance } ?? false
        }
    }

    public static let slowSeconds: Float = 0.043
    /// The lower limit, for a far dead target and for the reach of projectile marks.
    public static let lowerSeconds: Float = 0.04
    public static let farDistance: Float = 1352

    /// The frame's smoothed seconds, slowed as the world is.
    public let seconds: Float

    public init(seconds: Float) {
        self.seconds = seconds
    }

    /// Whether the effects of a hit by `attacker` are left out: its blood, and a
    /// projectile's own decal and particle.
    public func skipsEffects(of attacker: ReferenceKey?) -> Bool {
        attacker != .player && seconds >= Self.slowSeconds
    }

    /// The same for the blood of `target`, which has two more rules when it is far.
    public func skipsBlood(of target: Target, struckBy attacker: ReferenceKey?) -> Bool {
        skipsEffects(of: attacker)
            || target.isFar && seconds >= (target.isDead ? Self.lowerSeconds : Self.slowSeconds)
    }

    /// What the camera limit of a projectile's decal and sound is divided by.
    public func markLimitDivisor(firedBy attacker: ReferenceKey?) -> Float {
        guard seconds >= Self.lowerSeconds else { return 1 }
        return skipsEffects(of: attacker) ? 4 : 2
    }
}
