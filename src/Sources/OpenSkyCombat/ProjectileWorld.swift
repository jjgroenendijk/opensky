// The world seam archery resolves a shot through, and the values on either
// side. Shaped like `MeleeCombatWorld`, plus a spawn pair: a stuck arrow is a
// `ReferenceSpawnState` spawn, so the seam returns a key and takes it back to
// remove the arrow. See docs/skyrim/combat/projectiles.md.

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyPhysics
public import OpenSkyProgressionInterface
import simd

/// Why a projectile stopped existing.
nonisolated public enum ProjectileOutcome: String, Equatable, Sendable, CaseIterable {
    /// Struck an actor capsule.
    case hitActor
    /// Struck placed static geometry.
    case hitStatic
    /// Travelled past the shorter of its PROJ `range` and
    /// `fVisibleNavmeshMoveDist` without touching anything.
    case outOfRange
    /// Ran out its PROJ `lifetime`.
    case expired
    /// Removed by a reset — a teleport, a world-state reload, the readout's clear.
    case cancelled
    /// Set off in the air by its PROJ explosion timer or proximity.
    case detonated
    /// Broken in flight: an explosion moved it to a `DEST` stage that disables or destroys it.
    case destroyed

    /// Whether the projectile ended by touching something.
    public var isImpact: Bool {
        self == .hitActor || self == .hitStatic
    }
}

/// One finished shot, kept for the readout's last-trajectory readout: spawn
/// point, impact point, and flight time.
nonisolated public struct ProjectileTrace: Equatable, Sendable {
    /// Where it ended. For a miss this is simply where it was given up on.
    public let endPosition: SIMD3<Float>
    /// Seconds of flight.
    public let flightTime: Float
    /// Path length travelled, world units.
    public let travelled: Float
    /// How far below the aim line it ended, world units. Zero for a shot with
    /// no gravity.
    public let drop: Float
    public let outcome: ProjectileOutcome
    /// What it hit, when it hit an actor.
    public let target: ReferenceKey?
    /// Health actually taken off; zero for a miss or an unarmoured non-actor.
    /// A spell takes health off through the effect runtime instead, so this
    /// stays zero for one and `spellHit` carries what it did.
    public let appliedDamage: Float
    /// The MATT type of the surface struck, which the impact chain resolved against.
    public var material: FormID?
    /// Whether the arrow was left in the world at the impact point.
    public let stuck: Bool
    /// Whether the arrow bounced off instead of sticking.
    public var bounced = false
    /// What a landed spell applied, or nil for an arrow and for a spell that reached
    /// nobody.
    public let spellHit: SpellHitReport?
    /// Whether this hit should make its target hostile: every arrow, and a
    /// spell whose effects are hostile. Read by the combat loop, so a healing
    /// spell cast at a follower does not start a fight.
    public let provokes: Bool
    /// What an arrow did to the actor it struck.
    public var blow: ArrowBlowResult?
    /// Who fired it, and the arrow it carried. Nil for a trace built without a shot.
    public var shooter: ReferenceKey?
    public var arrow: ArrowPayload?
}

/// One arrow left standing in whatever it hit.
nonisolated public struct StuckProjectile: Equatable, Sendable {
    /// The `AMMO` that a taker gets.
    public let base: FormID
    public let location: CellSceneLocation
    public var position: SIMD3<Float>
    /// Rotation in the same radians `PlacedReference.Placement` uses, aligned
    /// with the flight direction at impact so the shaft points into the surface.
    public var rotation: SIMD3<Float>
    /// The reference it stuck in, for the readout. Nil for terrain and for
    /// anything the sweep could not name.
    public let host: FormID?
    public var activation = ProjectileActivation()
    /// Set by the first use of a projectile with Can Be Disabled.
    public var isDisabled = false
    /// The model it flew with, which it keeps.
    public var model: String?
    /// How fast it leaves the surface it bounced off; nil for one that stuck.
    public var bounceVelocity: SIMD3<Float>?
    /// What it follows. Nil in the land and for one that bounced.
    public var hold: ArrowHold?

    public var placement: PlacedReference.Placement {
        get { PlacedReference.Placement(position: position, rotation: rotation) }
        set { (position, rotation) = (newValue.position, newValue.rotation) }
    }
}

/// What became of the speed a bounced arrow was given.
nonisolated public enum ThrownArrowState: Equatable, Sendable {
    /// Its cell does not hold it yet.
    case waiting
    case thrown
    /// Its model has no body that can move.
    case bodiless
}

/// Everything the archery runtimes need from the session around them. It refines
/// `WeaponEnchantmentApplying`, so bows and blades share one implementation.
@MainActor
public protocol ProjectileWorld: ScriptHitReporting, SkillUseReporting, SpellHitApplying,
    WeaponEnchantmentApplying, ImpactMaterialReading, StuckArrowWorld
{
    /// Where the player is aiming from, this frame.
    var projectileShooter: ProjectileShooter { get }

    /// The auto-aim target of a player shot from `shooter`, or nil when no enemy
    /// or teammate shows inside the window around the crosshair.
    func projectileAutoAim(from shooter: ProjectileShooter) -> ProjectileAimCandidate?

    /// Where a player shot from `shooter` aims: the centre of `pick`, or the point under the
    /// crosshair. Nil when the shot does not turn.
    func projectileAimPoint(
        from shooter: ProjectileShooter, pick: ProjectileAimCandidate?
    ) -> SIMD3<Float>?

    /// Where the player's arrow or bolt leaves the hand, or nil without a player.
    func arrowLaunchPoint(isBolt: Bool) -> SIMD3<Float>?

    /// Every actor a shot could hit. Actors only — the caller's filter, not the
    /// runtime's, exactly as `MeleeCombatWorld.meleeTargets()` is. The same
    /// `MeleeTarget` value, because a capsule is a capsule and a second type
    /// naming the same three fields would only be able to disagree with it.
    func projectileTargets() -> [MeleeTarget]

    /// Whether the rays of a flame pass `target`: a ghost, or the mount the shooter rides.
    func flamePasses(_ target: ReferenceKey, from shooter: ReferenceKey) -> Bool

    /// First static-collision touch along `query`, or nil where it is clear.
    /// Normally `ShapeSweeper.firstHit` over the streamer's broadphase.
    func sweepProjectile(_ query: ShapeSweepQuery) -> ShapeSweepHit?
    /// The same with the land and every loose body, on the Havok layers `layers` only.
    func sweepProjectile(_ query: ShapeSweepQuery, meeting layers: Set<UInt8>?) -> ShapeSweepHit?

    /// Takes `amount` off `target`'s health. `shooter` is who fired it: the player,
    /// or a trap whose script called `Weapon.Fire`.
    ///
    /// - Returns: true when the damage was actually applied, so a hit on a
    ///   reference with no actor-value state is reported rather than silently
    ///   counted as a hit that did nothing.
    @discardableResult
    func applyProjectileDamage(
        _ amount: Float, to target: ReferenceKey, from shooter: ReferenceKey
    ) -> Bool
    /// The same with the contact point, which picks the body part struck, and the shield.
    func landArrow(_ blow: ArrowBlow) -> ArrowBlowResult
    /// The first body of `target` on `line`: its own, a held weapon's, or its shield's.
    func bodyStrike(on target: ReferenceKey, along line: RaySegment) -> ActorBodyStrike?
    /// The material an arrow strikes on the shield `target` blocks with.
    func shieldBlockMaterial(of target: ReferenceKey) -> FormID?

    /// A projectile left its shooter; the session shows its muzzle flash.
    func projectileLaunched(_ projectile: LiveProjectile)
    /// Plays one resolved impact at the contact point.
    func playProjectileImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>)
    /// Places the `HAZD` a spell projectile's impact names, with what its launch passes.
    func placeImpactHazard(_ hazard: FormID, at position: SIMD3<Float>, launch: HazardLaunch)
    /// A projectile of `shooter` made a sound at `position` by its impact or its
    /// explosion. `level` is the record's sound level.
    func noteProjectileSound(level: UInt32?, at position: SIMD3<Float>, by shooter: ReferenceKey)

    /// Removes one arrow of `ammunition` from the player's inventory.
    /// - Returns: true when one was removed. False stops the shot: an empty quiver must
    ///   not fire.
    @discardableResult
    func consumeArrow(_ ammunition: FormID) -> Bool

    /// Puts a stuck arrow into the world.
    ///
    /// - Returns: the generated reference key it was spawned under, or nil when
    ///   the session cannot spawn — a synthetic scene, or a shot with no cell.
    @discardableResult
    func spawnStuckProjectile(_ arrow: StuckProjectile) -> ReferenceKey?

    /// Gives the bounced arrow `key` its speed, once it has a body.
    func throwArrow(_ key: ReferenceKey, velocity: SIMD3<Float>) -> ThrownArrowState
    /// What `actor` does with the projectiles that hang on it.
    func projectileHost(_ actor: ReferenceKey) -> ProjectileHost

    /// Takes a stuck arrow back out, for the count cap and for a cell that has
    /// unloaded.
    func removeStuckProjectile(_ key: ReferenceKey)

    /// Which cells are resident right now, so stuck arrows can leave with the
    /// cell that holds them. An empty set means "nothing is streamed", which
    /// leaves every stuck arrow alone rather than evicting all of them.
    func residentProjectileCells() -> Set<CellSceneLocation>

    /// Raises one census-named event on the player's graph.
    ///
    /// - Returns: true when the graph declared the name, which is how an event
    ///   that could not be delivered becomes visible instead of assumed.
    @discardableResult
    func raiseArcheryEvent(_ name: String) -> Bool

    @discardableResult
    func giveRecoveredArrow(_ ammunition: FormID, to target: ReferenceKey) -> Bool
    func showArcheryNotice(_ text: String)
    func arrowRecoveryMultiplier(of shooter: ReferenceKey) -> Float
    /// Whether a shot from `shooter` would land on `target` unseen, read before the damage.
    func projectileIsSneakAttack(by shooter: ReferenceKey, on target: ReferenceKey) -> Bool
    /// The living actors hostile to `shooter` that can set off its mine.
    func mineTriggers(for shooter: ReferenceKey) -> [MeleeTarget]
    /// The living actors that can set off a placed rune, the player among them, without
    /// the members of `faction`.
    func placedMineTriggers(sparing faction: ReferenceKey?) -> [MeleeTarget]
    /// The player's roll against a mine: true when the mine goes off for the player.
    func playerSetsOffMine() -> Bool
    /// True in an exterior cell, where a mine reaches farther.
    var projectileIsOutdoors: Bool { get }
    /// The shooter's skill for the weapon that fired an explosive shot, or nil.
    func explosiveShotSkill(of shooter: ReferenceKey) -> Float?
    /// Deals destruction damage to the placed object `reference`. False when it is not
    /// destructible.
    @discardableResult
    func applyProjectileDestruction(
        _ amount: Float, to reference: FormID, by shooter: ReferenceKey
    ) -> Bool
    /// Where the player's shot is aimed when a kill cam follows it, or nil when none
    /// plays. `aimTarget` is the aim help's actor.
    func projectileKillCamAim(for projectile: LiveProjectile, aimTarget: ReferenceKey?)
        -> SIMD3<Float>?
}

extension ProjectileWorld {
    public func projectileLaunched(_: LiveProjectile) {}

    public func sweepProjectile(
        _ query: ShapeSweepQuery, meeting _: Set<UInt8>?
    ) -> ShapeSweepHit? {
        sweepProjectile(query)
    }

    public func throwArrow(_: ReferenceKey, velocity _: SIMD3<Float>) -> ThrownArrowState {
        .thrown
    }

    public func projectileHost(_: ReferenceKey) -> ProjectileHost {
        .awake
    }

    /// Puts one arrow into `target`'s inventory. False where nothing holds items.
    @discardableResult
    public func giveRecoveredArrow(_: FormID, to _: ReferenceKey) -> Bool {
        false
    }

    /// Shows a HUD notice, such as the empty-quiver message.
    public func showArcheryNotice(_: String) {}

    /// The shooter's `Mod Recover Arrow Chance` perks, as a factor on the chance.
    public func arrowRecoveryMultiplier(of _: ReferenceKey) -> Float {
        1
    }

    public func projectileIsSneakAttack(by _: ReferenceKey, on _: ReferenceKey) -> Bool {
        false
    }

    public func mineTriggers(for shooter: ReferenceKey) -> [MeleeTarget] {
        projectileTargets().filter { $0.key != shooter }
    }

    public func explosiveShotSkill(of _: ReferenceKey) -> Float? {
        nil
    }

    public func projectileKillCamAim(for _: LiveProjectile, aimTarget _: ReferenceKey?)
        -> SIMD3<Float>?
    {
        nil
    }
}

extension ProjectileWorld {
    /// A world that knows no hostile actors aims nothing.
    public func projectileAutoAim(from _: ProjectileShooter) -> ProjectileAimCandidate? {
        nil
    }

    public func projectileAimPoint(
        from _: ProjectileShooter, pick: ProjectileAimCandidate?
    ) -> SIMD3<Float>? {
        pick?.centre
    }

    public func arrowLaunchPoint(isBolt _: Bool) -> SIMD3<Float>? {
        nil
    }
}

/// A world without body parts and shields lands an arrow the same at any point.
extension ProjectileWorld {
    public func landArrow(_ blow: ArrowBlow) -> ArrowBlowResult {
        let landed = applyProjectileDamage(blow.amount, to: blow.target, from: blow.shooter)
        return ArrowBlowResult(landed: landed, damage: MeleeDamageResult(
            base: blow.amount, blockedFraction: 0, applied: landed ? blow.amount : 0
        ))
    }

    public func bodyStrike(on _: ReferenceKey, along _: RaySegment) -> ActorBodyStrike? {
        nil
    }
}
