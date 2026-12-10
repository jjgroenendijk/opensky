// The calls the session makes on `CombatCoordinator` outside a frame step. Each
// forwards to the part that answers it.

public import OpenSkyActorsInterface
public import OpenSkyBehavior
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyMagicInterface
public import OpenSkyPhysics
public import OpenSkyProgressionInterface

extension CombatCoordinator {
    public var meleeAttacker: MeleeAttacker {
        shared.meleeAttacker
    }

    public var projectileShooter: ProjectileShooter {
        projectileWorld.projectileShooter
    }

    public func projectileTargets() -> [MeleeTarget] {
        projectileWorld.projectileTargets()
    }

    public func sweepProjectile(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
        projectileWorld.sweepProjectile(query)
    }

    public func combatActor(key: ReferenceKey) -> CombatActorObservation? {
        loopWorld.combatActor(key: key)
    }

    public func engagedEnemy(playerFeet: SIMD3<Float>) -> CombatActorObservation? {
        loopWorld.engagedEnemy(playerFeet: playerFeet)
    }

    public func combatHostility(of key: ReferenceKey) -> ActorHostility {
        loopWorld.combatHostility(of: key)
    }

    @discardableResult
    public func raiseCombatEvent(_ name: String, on target: ReferenceKey?) -> Bool {
        loopWorld.raiseCombatEvent(name, on: target)
    }

    public func writeCombatVariable(_ value: BehaviorVariableValue, named name: String) {
        loopWorld.writeCombatVariable(value, named: name)
    }

    @discardableResult
    public func applyHealthDamage(
        _ amount: Float,
        to target: ReferenceKey,
        attacker: ReferenceKey?,
        canSever: Bool
    ) -> Bool {
        shared.damage.applyHealthDamage(amount, to: target, attacker: attacker, canSever: canSever)
    }

    @discardableResult
    public func applyFall(height: Float, speed: Float, to actor: ReferenceKey) -> Float {
        let damage = shared.damage.applyFall(height: height, speed: speed, to: actor)
        if damage > 0 {
            reactToPain(actor, cause: .hardLanding)
        }
        return damage
    }

    /// Health lost to the world, such as damaging water: no attacker, no `OnHit`, and the
    /// difficulty of damage taken by the player or dealt by the player to an NPC.
    @discardableResult
    public func applyEnvironmentDamage(_ amount: Float, to target: ReferenceKey) -> Bool {
        guard amount > 0 else { return false }
        let isPlayer = target == .player
        let scaled = DifficultyDamage.scaled(
            amount, attackerIsPlayer: !isPlayer, targetIsPlayer: isPlayer,
            multipliers: shared.damage.difficultyMultipliers
        )
        return scaled > 0 && shared.world.damageHealth(by: scaled, of: target)
    }

    public func isInKillMove(_ key: ReferenceKey) -> Bool {
        shared.world.isInKillMove(key)
    }

    /// Starts a pain reaction unless `actor` reacted within `fPainDelay`.
    /// See docs/engine/hit-reactions.md#pain-reaction.
    @discardableResult
    public func reactToPain(_ actor: ReferenceKey, cause: PainCause) -> Bool {
        guard
            shared.loop?.world?.combatActor(key: actor)?.isDead != true,
            !shared.world.movement.isKnockedDown(actor),
            !shared.world.movement.isRagdolling(actor),
            shared.painWaits.react(actor, delay: shared.pain.delaySeconds)
        else { return false }
        let reaction = PainReaction(actor: actor, cause: cause, settings: shared.pain)
        shared
            .painReactions = Array(
                (shared.painReactions + [reaction])
                    .suffix(Self.painReadoutLimit)
            )
        shared.pendingCommands.append(.painReaction(reaction))
        return true
    }

    /// The pain reactions the state read keeps.
    static let painReadoutLimit = 8

    /// The last pain reactions, oldest first.
    public var painReactions: [PainReaction] {
        shared.painReactions
    }

    @discardableResult
    public func forceKnockBack(_ target: ReferenceKey, damage: Float) -> HitKnock? {
        shared.damage.forceKnockBack(target, damage: damage)
    }

    public var impulses: ImpulseRuntime? {
        shared.explosions.impulses
    }

    public func adjustingForDifficulty(_ use: SkillUseEvent) -> SkillUseEvent {
        shared.damage.adjustingForDifficulty(use)
    }

    @discardableResult
    public func notePlayerSneaking(_ isSneaking: Bool) -> SpellHitReport? {
        PerkNotes(owner: self).notePlayerSneaking(isSneaking)
    }

    public func perkGraphFlagChanges() -> [String: Bool] {
        PerkNotes(owner: self).perkGraphFlagChanges()
    }

    /// The first weapon the player has equipped, or nil when unarmed.
    public func playerWeapon() -> Weapon? {
        shared.gear.playerWeapon()
    }

    public var bowZoomTimeScale: Float {
        shared.gear.bowZoomTimeScale
    }
}

extension CombatCoordinator {
    /// Notes sneaking for perks and reads the perk graph flags.
    struct PerkNotes {
        let owner: CombatCoordinator

        @discardableResult
        func notePlayerSneaking(_ isSneaking: Bool) -> SpellHitReport? {
            let shared = owner.shared
            return shared.perks.notePlayerSneaking(isSneaking)
        }

        func perkGraphFlagChanges() -> [String: Bool] {
            let shared = owner.shared
            return shared.perks.perkGraphFlagChanges()
        }
    }
}
