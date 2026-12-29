public import OpenSkyActorsInterface
public import OpenSkyBehavior
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyPhysics
public import OpenSkyProgressionInterface

/// What the world adapters use of `CombatCoordinator`.
public protocol CombatPort: AnyObject {
    associatedtype ArcheryRuntime: ArcheryRuntimePort
    associatedtype CombatLoopRuntime: CombatLoopRuntimePort
    associatedtype ExplosionRuntime: ExplosionRuntimePort
    associatedtype ImpulseRuntime: ImpulseRuntimePort
    associatedtype MeleeCombatRuntime: MeleeCombatRuntimePort
    func adjustingForDifficulty(_ use: SkillUseEvent) -> SkillUseEvent
    func advanceLoop(by delta: Float) -> [CombatCommand]
    @discardableResult func applyFall(height: Float, speed: Float, to actor: ReferenceKey) -> Float
    @discardableResult func reactToPain(_ actor: ReferenceKey, cause: PainCause) -> Bool
    @discardableResult func applyEnvironmentDamage(_ amount: Float, to target: ReferenceKey) -> Bool
    var painReactions: [PainReaction] { get }
    var painSettings: PainSettings { get }
    func isInKillMove(_ key: ReferenceKey) -> Bool
    @discardableResult func applyHealthDamage(
        _ amount: Float,
        to target: ReferenceKey,
        attacker: ReferenceKey?
    ) -> Bool
    var archery: ArcheryRuntime? { get }
    /// The ridden-mount gate every start of combat passes.
    var riddenMountGate: RiddenMountGateRead { get set }
    /// What `state assist` shows of the combat helper rules.
    var assistReadout: CombatAssistReadout { get }
    var projectileReadout: ProjectileReadout { get }
    func combatActor(key: ReferenceKey) -> CombatActorObservation?
    var combatLoopSnapshot: CombatLoopSnapshot { get }
    var difficulty: DifficultyLevel { get set }
    /// The factor of the difficulty on damage where only the victim counts, as for magic.
    func difficultyFactor(onDamageTo victim: ReferenceKey) -> Float
    func engagedEnemy(playerFeet: SIMD3<Float>) -> CombatActorObservation?
    var explosions: ExplosionRuntime { get }
    @discardableResult func forceKnockBack(_ target: ReferenceKey, damage: Float) -> HitKnock?
    var impulses: ImpulseRuntime? { get }
    var isTimeSlowed: Bool { get set }
    var isWeaponDrawn: Bool { get }
    var items: ItemDefinitionStore? { get }
    var lastFall: FallOutcome? { get }
    var loop: CombatLoopRuntime? { get }
    var melee: MeleeCombatRuntime? { get }
    var meleeAttacker: MeleeAttacker { get }
    var meleeCombatSnapshot: MeleeCombatSnapshot { get }
    @discardableResult func notePlayerSneaking(_ isSneaking: Bool) -> SpellHitReport?
    var playerActionFacts: ActorActionFacts? { get }
    /// Ends the player's swing in progress, so `GetAttackState` reads 0.
    func clearPlayerAttackState()
    func playerWeapon() -> Weapon?
    func prepareForPersistence() -> [CombatCommand]
    var projectileShooter: ProjectileShooter { get }
    func projectileTargets() -> [MeleeTarget]
    /// Whom a touch spell of `caster` can reach, best first, without a test of sight.
    func touchOrder(of caster: ReferenceKey) -> [ReferenceKey]
    @discardableResult func raiseCombatEvent(_ name: String, on target: ReferenceKey?) -> Bool
    func sweepProjectile(_ query: ShapeSweepQuery) -> ShapeSweepHit?
    func writeCombatVariable(_ value: BehaviorVariableValue, named name: String)
    func advanceArchery(
        events: [String],
        intent: ArcheryIntent,
        isPlayerControlled: Bool,
        delta: Float
    ) -> [CombatCommand]
    func perkGraphFlagChanges() -> [String: Bool]

    func advanceMelee(
        events: [String],
        intent: MeleeIntent,
        isPlayerControlled: Bool
    ) -> [CombatCommand]
    var bowZoomTimeScale: Float { get }
    func combatHostility(of key: ReferenceKey) -> ActorHostility
    /// A weapon's damage as the item card shows it, after the player's skill and perks.
    func shownDamage(of item: FormID, temperLevel: Int32) -> Int?
    /// An armour piece's rating as the item card shows it, after skill and perks.
    func shownArmourRating(of item: FormID, temperLevel: Int32) -> Float?
    /// The armour the bar adds to the worn pieces, from spells such as Oakflesh.
    var shownArmourBonus: Float { get }
}

extension CombatPort {
    /// The projectiles in flight; none before archery starts.
    public var liveProjectiles: [LiveProjectile] {
        archery?.projectiles.live ?? []
    }

    public var projectileImpacts: ArcheryRuntime.ProjectileRuntime.MeleeImpactResolver? {
        archery?.projectiles.impacts
    }

    /// The projectiles that hang where they hit.
    public var hungProjectiles: [HungProjectile] {
        archery?.projectiles.hung ?? []
    }

    @discardableResult public func removeArrows(hungOn actor: ReferenceKey) -> Int {
        archery?.projectiles.removeArrows(hungOn: actor) ?? 0
    }

    /// Nil for a reference that is no stuck projectile.
    public func activateStuckProjectile(_ key: ReferenceKey) -> StuckProjectileUse? {
        archery?.projectiles.activateStuck(key)
    }

    /// The record rules of a stuck projectile, nil for any other reference.
    public func stuckProjectileActivation(_ key: ReferenceKey) -> ProjectileActivation? {
        archery?.projectiles.stuckActivation(key)
    }

    /// Whether the player's weapon is out; nil before melee starts.
    public var meleeWeaponInHand: Bool? {
        melee?.state.drawState.isWeaponInHand
    }
}
