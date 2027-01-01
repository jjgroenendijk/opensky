// The casting half of `CombatLoopWorld` for a world with no caster runtime.

public import OpenSkyActorsInterface
public import OpenSkyBehavior
@testable public import OpenSkyCombat
public import OpenSkyCombatInterface
@testable public import OpenSkyFormatsESM
public import OpenSkyGameData

/// A `CombatLoopWorld` whose actors have nothing to cast, so every fight is a
/// melee fight. No actor reacts to the player, so no hit counts as friendly fire.
@MainActor
public protocol NoCasterCombatWorld: StillCombatWorld {}

/// A `CombatLoopWorld` without movers, collision, or actor values.
@MainActor
public protocol StillCombatWorld: CombatLoopWorld, NoSurfaceWorld {}

extension StillCombatWorld {
    public func turnCombatActor(
        _ actor: CombatActorObservation, toward point: SIMD3<Float>, as _: CombatTurn
    ) {
        turnCombatActor(actor.key, toward: point)
    }
}

extension StillCombatWorld {
    public func combatTargetVelocity(of _: ReferenceKey) -> SIMD3<Float> {
        .zero
    }

    public func combatAimPoint(of _: NPCSpellAim, at _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }

    public func combatSideRunSpeeds(of _: ReferenceKey) -> CombatSideSpeeds? {
        nil
    }

    public var combatPeace: any CombatPeaceWorld {
        NoCombatPeace()
    }

    public var combatWitnesses: any CombatWitnessWorld {
        NoCombatWitnesses()
    }

    public func combatLineIsOpen(from _: SIMD3<Float>, to _: SIMD3<Float>) -> Bool {
        true
    }

    public func combatAttackClips(
        of _: ReferenceKey, right _: CombatHandType, left _: CombatHandType
    ) -> [String: AttackClipReach]? {
        nil
    }

    public func combatSweeps(_: CombatBlow) -> Bool {
        false
    }

    /// An actor without actor values is unaggressive.
    public func combatIgnoresFriendlyHits(_: ReferenceKey) -> Bool {
        false
    }

    public func combatAggression(of _: ReferenceKey) -> Float {
        0
    }

    /// A world without the player's melee state has no weapon to match.
    public var combatPlayerWeaponOut: Bool {
        false
    }

    public func combatPathPoint(of _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }

    public func combatPathEnd(of _: ReferenceKey, to _: SIMD3<Float>) -> SIMD3<Float>? {
        nil
    }

    public func combatStandsOnNavmesh(_: ReferenceKey) -> Bool {
        true
    }

    public func payCombatHitFrame(
        _: NPCAttack, rightHand _: MeleeWeaponProfile, of _: ReferenceKey
    ) {}

    /// A world without movers keeps the pace a walk started with.
    public func repaceCombatActor(
        _: ReferenceKey, to _: SIMD3<Float>, pace _: CombatPace
    ) -> Bool {
        false
    }
}

extension NoCasterCombatWorld {
    public func combatStamina(of _: ReferenceKey) -> Float? {
        nil
    }

    public func combatShieldRating(of _: ReferenceKey) -> Float? {
        nil
    }

    public func combatPlayerMelee() -> CombatPlayerMelee? {
        nil
    }

    public func sayCombatBash(by _: ReferenceKey, to _: ReferenceKey) {}

    public func knockDownCombatTarget(
        _: ReferenceKey, from _: SIMD3<Float>, magnitude _: Float, staggerMult _: Float
    ) {}

    public func lookCombatActor(_: ReferenceKey, at _: ReferenceKey?, seconds _: Float?) {}

    public func combatAimPoint(
        of _: CombatActorObservation, at _: SIMD3<Float>, velocity _: SIMD3<Float>
    ) -> SIMD3<Float>? {
        nil
    }

    /// A world without factions has no NPC foes.
    public func combatReaction(of _: ReferenceKey, toward _: ReferenceKey) -> ActorReaction? {
        nil
    }

    public func combatIsHostile(_: ReferenceKey, toward _: ReferenceKey) -> Bool {
        false
    }

    /// No followers, no Morality, and no crimes: every helper helps by Assistance alone.
    public func combatIsTeammate(_: ReferenceKey) -> Bool {
        false
    }

    public func combatMorality(of _: ReferenceKey) -> Float {
        0
    }

    public func combatCrimeStanding(
        of _: ReferenceKey, judgedBy _: ReferenceKey
    ) -> CombatCrimeStanding {
        .clean
    }

    public func combatIsGuard(_: ReferenceKey) -> Bool {
        false
    }

    public func combatAttacksPlayerOnSightForCrimes(_: ReferenceKey) -> Bool {
        false
    }

    /// A world without destructible objects damages none.
    public func damageCombatDestructible(_: ReferenceKey, amount _: Float) {}

    /// A world that runs no NPC graphs writes nothing, and its graphs never hold a draw.
    public func writeCombatActorVariable(
        _: BehaviorVariableValue, named _: String, on _: ReferenceKey
    ) {}

    public func combatGraphTook(_: String, on _: ReferenceKey) -> Bool? {
        false
    }

    public func combatDrawClip(
        of _: ReferenceKey, isSheathing _: Bool, after _: String?
    ) -> WeaponDrawClip {
        .missing
    }

    public func combatIsInKillMove(_: ReferenceKey) -> Bool {
        false
    }

    public func combatUsesFurniture(_: ReferenceKey) -> Bool {
        false
    }

    public func combatPackageWeaponDrawnActors() -> Set<ReferenceKey> {
        []
    }

    public func combatActorVariable(named _: String, on _: ReferenceKey) -> BehaviorVariableValue? {
        nil
    }

    public func combatLeftHandItem(of _: ReferenceKey) -> CombatHandType? {
        nil
    }

    public func combatGraphIsAttackReady(_: ReferenceKey) -> Bool? {
        nil
    }

    /// A melee-only world has no shot that anything could block.
    public func combatLineIsClear(_: CombatFireLine) -> Bool {
        true
    }

    /// A melee-only world looses no arrows.
    public func fireCombatArrow(_: CombatArrowShot) -> Bool {
        false
    }

    /// A world that reads no races carries no disease.
    public func combatAttackDisease(of _: ReferenceKey, event _: String) -> ReferenceKey? {
        nil
    }

    public func combatDiseaseResist(of _: ReferenceKey) -> Float? {
        nil
    }

    public func contractCombatDisease(_: ReferenceKey, on _: ReferenceKey) -> Bool {
        false
    }

    public func sayCombatWarning(by _: ReferenceKey, to _: ReferenceKey) {}

    public func combatReaction(toPlayerOf _: ReferenceKey) -> ActorReaction? {
        nil
    }
}
