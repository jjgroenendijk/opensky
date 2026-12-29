// The advance radii of one fighter and the settings of its approach.
// See docs/skyrim/combat/approach.md#advance-radii.

import Foundation
import OpenSkyGameData

/// Where an approach starts to run and where it reaches its base speed.
nonisolated public struct CombatAdvanceRadii: Equatable, Sendable {
    public var inner: Float
    public var outer: Float

    public init(inner: Float, outer: Float) {
        self.inner = inner
        self.outer = outer
    }

    public func adding(reach: Float) -> Self {
        Self(inner: inner + reach, outer: outer + reach)
    }
}

/// What the radii of one fighter depend on beside its style.
nonisolated public struct CombatAdvanceSituation: Equatable, Sendable {
    public var targetIsStaggered = false
    /// The fighters on the same target, this one included.
    public var groupSize = 1
    /// Infinite for a fighter that took no damage in this fight.
    public var secondsSinceDamaged: Float = .infinity
    /// How far the fighter's reach and the reach of the target's weapon differ.
    public var reachDifference: Float = 0

    public init() {}
}

nonisolated public struct CombatAdvanceSettings: Equatable, Sendable {
    /// The style's Offensive Mult, Defensive Mult, and Group Offensive Mult.
    public var offensive: Float = 0.5
    public var defensive: Float = 0.5
    public var groupOffensive: Float = 1
    /// `fCombatAdvanceInnerRadius...` and `fCombatAdvanceOuterRadius...`.
    public var innerRadius = CombatRadii(low: 0, mid: 0, high: 256)
    public var outerRadius = CombatRadii(low: 128, mid: 256, high: 512)
    /// `fCombatAdvanceRadiusStaggerMult`: the defense share left against a staggered target.
    public var staggerMult: Float = 0
    /// `fCombatGroupOffensiveMultMin`: the least offense share left in a group.
    public var groupOffensiveMin: Float = 0.1
    /// `fCombatAdvanceLastDamagedThreshold`, in seconds.
    public var lastDamagedSeconds: Float = 10
    /// `fCombatApproachTargetSprintStopRange` and `...SprintStopMovingRange`.
    public var sprintStopRange: Float = 768
    public var sprintStopMovingRange: Float = 0
    /// `fCombatApproachTargetSlowdownVelocityAngle`.
    public var slowdownAngleDegrees: Float = 135
    /// `fCombatApproachTargetUpdateTime` and `...SlowdownUpdateTime`: seconds between two
    /// looks at the pace.
    public var updateSeconds: Float = 0.25
    public var slowdownUpdateSeconds: Float = 0.05

    public init() {}

    /// The radii without the fighter's reach.
    public func radii(_ situation: CombatAdvanceSituation) -> CombatAdvanceRadii {
        let defense = situation.targetIsStaggered ? defensive * staggerMult : defensive
        let level = CombatApproachRule.radiusLevel(
            offensive: offensive * Self.groupShare(
                of: situation.groupSize, offensive: groupOffensive, least: groupOffensiveMin
            ),
            defensive: defense
        )
        let radii = CombatAdvanceRadii(
            inner: innerRadius.radius(at: level), outer: outerRadius.radius(at: level)
        )
        // Above the middle the style is defensive, which only a threatened fighter keeps.
        guard level > 0.5 else { return radii }
        let isThreatened = situation.secondsSinceDamaged <= lastDamagedSeconds
            && situation.reachDifference <= radii.inner
        return isThreatened ? radii : CombatAdvanceRadii(
            inner: innerRadius.radius(at: 0.5), outer: outerRadius.radius(at: 0.5)
        )
    }

    /// GroupOffensive^(n - 1), never below the least share, for a style that holds back in
    /// a group.
    public static func groupShare(of size: Int, offensive: Float, least: Float) -> Float {
        guard size > 1, offensive < 1 else { return 1 }
        return max(pow(max(offensive, 0), Float(size - 1)), least)
    }
}

nonisolated extension CombatApproachRule {
    /// Where a style lies between the `Min` and `Max` radii: the Defensive Mult less the
    /// Offensive Mult, moved from -1...1 to 0...1.
    public static func radiusLevel(offensive: Float, defensive: Float) -> Float {
        let difference = defensive - offensive
        return difference.isFinite ? min(max((difference + 1) / 2, 0), 1) : 0.5
    }
}

nonisolated extension CombatAISettings {
    mutating func readAdvance(store: GameSettingStore) {
        let values: [(String, WritableKeyPath<Self, Float>)] = [
            ("fCombatAdvanceRadiusStaggerMult", \.advance.staggerMult),
            ("fCombatGroupOffensiveMultMin", \.advance.groupOffensiveMin),
            ("fCombatAdvanceLastDamagedThreshold", \.advance.lastDamagedSeconds),
            ("fCombatApproachTargetSprintStopRange", \.advance.sprintStopRange),
            ("fCombatApproachTargetSprintStopMovingRange", \.advance.sprintStopMovingRange),
            ("fCombatApproachTargetSlowdownVelocityAngle", \.advance.slowdownAngleDegrees),
            ("fCombatApproachTargetUpdateTime", \.advance.updateSeconds),
            ("fCombatApproachTargetSlowdownUpdateTime", \.advance.slowdownUpdateSeconds)
        ]
        for (editorID, keyPath) in values {
            store.read(editorID, into: &self, keyPath)
        }
    }
}
