// The numbers of a dodge, and what a readout shows of one fighter's watch on the threats.
// See docs/skyrim/ai/danger-avoidance.md#dodging.

import OpenSkyFormatsESM
public import OpenSkyGameData

/// `fCombatDodge*` game settings.
nonisolated public struct DangerSettings: Equatable, Sendable {
    /// The time ahead that a fighter's list of threats covers.
    public static let listSeconds: Float = 1
    /// How long a fighter stands still for a threat that passes in front of it.
    public static let standSeconds: Double = 1
    /// How often the list is made again, and how often at most when a new threat exists.
    public static let lookSeconds = 0.25
    public static let newThreatLookSeconds = 0.125

    public var reactionTime: Float = 0.15
    public var movingReactionTime: Float = 0.25
    public var anticipateTime: Float = 2
    public var bufferDistance: Float = 64
    public var acceptableScoreMult: Float = 0.5
    public var chanceMin: Float = 0
    public var chanceMax: Float = 1

    public static let vanilla = DangerSettings()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fCombatDodgeReactionTime", into: &settings, \.reactionTime)
        store.read("fCombatDodgeMovingReactionTime", into: &settings, \.movingReactionTime)
        store.read("fCombatDodgeAnticipateThreatTime", into: &settings, \.anticipateTime)
        store.read("fCombatDodgeBufferDistance", into: &settings, \.bufferDistance)
        store.read(
            "fCombatDodgeAcceptableThreatScoreMult", into: &settings, \.acceptableScoreMult
        )
        store.read("fCombatDodgeChanceMin", into: &settings, \.chanceMin)
        store.read("fCombatDodgeChanceMax", into: &settings, \.chanceMax)
        return settings
    }

    /// The chance to dodge for a combat style's Avoid Threat Chance.
    public func chance(style: Float) -> Float {
        chanceMin + (chanceMax - chanceMin) * style
    }
}

/// The sidestep a fighter takes.
nonisolated public struct DangerDodge: Equatable, Sendable {
    public var point: SIMD3<Float>
    /// Seconds the move takes at the actor's speed.
    public var seconds: Float
    public var threat: DangerThreat.ThreatID

    public init(point: SIMD3<Float>, seconds: Float, threat: DangerThreat.ThreatID) {
        self.point = point
        self.seconds = seconds
        self.threat = threat
    }
}

/// One fighter's watch on the threat list.
nonisolated public struct CombatDangerWatch: Equatable, Sendable {
    /// Seconds left of a sidestep, 0 when it does none.
    public var dodgeSeconds: Float = 0
    /// The score of the last list.
    public var score: Float = 0
    /// The newest sidestep.
    public var dodge: DangerDodge?
    public var dodgeCount = 0
    /// How often it stood still to let a threat pass.
    public var standCount = 0

    public init() {}
}

/// An actor's run speeds to its left and right, in units a second.
nonisolated public struct CombatSideSpeeds: Equatable, Sendable {
    /// The speed of an actor without movement data.
    public static let unknown = Self(left: 100, right: 100)

    public var left: Float
    public var right: Float

    public init(left: Float, right: Float) {
        self.left = left
        self.right = right
    }

    public func scaled(by scale: Float) -> Self {
        Self(left: left * scale, right: right * scale)
    }
}
