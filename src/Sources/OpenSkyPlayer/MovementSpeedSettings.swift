// The game settings that scale how fast an actor moves: worn weight, the in-between gaits,
// and the default turn rate. See docs/opensky/world/walk-mode.md#speed.

public import OpenSkyGameData

nonisolated public struct MovementSpeedSettings: Equatable, Sendable {
    /// `fMoveEncumEffect`: the share of speed full weight takes with a weapon drawn.
    public var encumbranceEffect: Float = 0.3
    /// `fMoveEncumEffectNoWeapon`: the same share with the weapon away.
    public var encumbranceEffectNoWeapon: Float = 0.15
    /// `fMoveWeightMin` (no plugin sets it) and `fMoveWeightMax`: the weight range.
    public var weightMin: Float = 0
    public var weightMax: Float = 115
    /// `fFastWalkInterpolationBetweenWalkAndRun` and `fJogInterpolationBetweenWalkAndRun`.
    public var fastWalkBlend: Float = 0.15
    public var jogBlend: Float = 0.65
    /// `fActorDefaultTurningSpeed`: radians a second for a walking actor.
    public var defaultTurnRate: Float = 6.2832
    /// `fCombatPathingAccelerationMult`, `fCombatPathingDecelerationMult`, and
    /// `fCombatPathingRotationAccelerationMult`: the ramp rates in combat pathing.
    public var combatAccelerationMult: Float = 2
    public var combatDecelerationMult: Float = 2
    public var combatRotationMult: Float = 2
    /// `fCombatApproachTargetSlowdownDecelerationMult`: the deceleration rate of a fighter
    /// that slows down near its target.
    public var combatSlowdownDecelerationMult: Float = 10
    /// `fCombatDodgeAccelerationMult` and `fCombatDodgeDecelerationMult`: the ramp rates of a
    /// fighter that steps aside from a threat.
    public var dodgeAccelerationMult: Float = 10
    public var dodgeDecelerationMult: Float = 10

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fMoveEncumEffect", into: &settings, \.encumbranceEffect)
        store.read("fMoveEncumEffectNoWeapon", into: &settings, \.encumbranceEffectNoWeapon)
        store.read("fMoveWeightMin", into: &settings, \.weightMin)
        store.read("fMoveWeightMax", into: &settings, \.weightMax)
        store.read("fFastWalkInterpolationBetweenWalkAndRun", into: &settings, \.fastWalkBlend)
        store.read("fJogInterpolationBetweenWalkAndRun", into: &settings, \.jogBlend)
        store.read("fActorDefaultTurningSpeed", into: &settings, \.defaultTurnRate)
        store.read("fCombatPathingAccelerationMult", into: &settings, \.combatAccelerationMult)
        store.read("fCombatPathingDecelerationMult", into: &settings, \.combatDecelerationMult)
        store.read(
            "fCombatPathingRotationAccelerationMult", into: &settings, \.combatRotationMult
        )
        store.read(
            "fCombatApproachTargetSlowdownDecelerationMult", into: &settings,
            \.combatSlowdownDecelerationMult
        )
        store.read("fCombatDodgeAccelerationMult", into: &settings, \.dodgeAccelerationMult)
        store.read("fCombatDodgeDecelerationMult", into: &settings, \.dodgeDecelerationMult)
        return settings
    }

    /// The speed share left under `weight`: 1 - effect x (min(weight, max) + min) / (max - min).
    /// With vanilla values, 115 worn weight and a drawn weapon leave 0.7.
    public func encumbranceFactor(weight: Float, weaponDrawn: Bool) -> Float {
        let range = weightMax - weightMin
        guard range > 0, weight.isFinite else { return 1 }
        let effect = weaponDrawn ? encumbranceEffect : encumbranceEffectNoWeapon
        let share = (min(max(weight, 0), weightMax) + weightMin) / range
        return max(0, 1 - effect * share)
    }

    /// An actor's speed adjustments: `SpeedMult` on every gait, and worn weight on a run.
    public func movement(
        wornWeight: Float, weaponDrawn: Bool, speedMult: Float
    ) -> ActorMovementSpeeds {
        ActorMovementSpeeds(
            multiplier: ActorMovementSpeeds.multiplier(speedMult: speedMult),
            runShare: encumbranceFactor(weight: wornWeight, weaponDrawn: weaponDrawn)
        )
    }
}
