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
        WorldCalls(owner: self).projectileShooter
    }

    public func projectileTargets() -> [MeleeTarget] {
        WorldCalls(owner: self).projectileTargets()
    }

    public func sweepProjectile(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
        WorldCalls(owner: self).sweepProjectile(query)
    }

    public func combatActor(key: ReferenceKey) -> CombatActorObservation? {
        WorldCalls(owner: self).combatActor(key: key)
    }

    public func engagedEnemy(playerFeet: SIMD3<Float>) -> CombatActorObservation? {
        WorldCalls(owner: self).engagedEnemy(playerFeet: playerFeet)
    }

    public func combatHostility(of key: ReferenceKey) -> ActorHostility {
        WorldCalls(owner: self).combatHostility(of: key)
    }

    @discardableResult
    public func raiseCombatEvent(_ name: String, on target: ReferenceKey?) -> Bool {
        WorldCalls(owner: self).raiseCombatEvent(name, on: target)
    }

    public func writeCombatVariable(_ value: BehaviorVariableValue, named name: String) {
        WorldCalls(owner: self).writeCombatVariable(value, named: name)
    }

    @discardableResult
    public func applyHealthDamage(
        _ amount: Float,
        to target: ReferenceKey,
        attacker: ReferenceKey?
    ) -> Bool {
        WorldCalls(owner: self)
            .applyHealthDamage(amount, to: target, attacker: attacker)
    }

    @discardableResult
    public func applyFall(height: Float, speed: Float, to actor: ReferenceKey) -> Float {
        let damage = WorldCalls(owner: self).applyFall(height: height, speed: speed, to: actor)
        if damage > 0 {
            reactToPain(actor, cause: .hardLanding)
        }
        return damage
    }

    /// Health lost to the world, such as damaging water: no attacker, no `OnHit`, and the
    /// difficulty of damage taken by the player or dealt by the player to an NPC.
    @discardableResult
    public func applyEnvironmentDamage(_ amount: Float, to target: ReferenceKey) -> Bool {
        WorldCalls(owner: self).applyEnvironmentDamage(amount, to: target)
    }

    public func isInKillMove(_ key: ReferenceKey) -> Bool {
        WorldCalls(owner: self).isInKillMove(key)
    }

    /// Starts a pain reaction unless `actor` reacted within `fPainDelay` or shows no pain.
    /// See docs/skyrim/combat/hit-reactions.md#pain-reaction.
    @discardableResult
    public func reactToPain(_ actor: ReferenceKey, cause: PainCause) -> Bool {
        WorldCalls(owner: self).reactToPain(actor, cause: cause)
    }

    /// The pain reactions the state read keeps.
    static let painReadoutLimit = 8

    /// The last pain reactions, oldest first.
    public var painReactions: [PainReaction] {
        shared.painReactions
    }

    public var painSettings: PainSettings {
        shared.pain
    }

    @discardableResult
    public func forceKnockBack(_ target: ReferenceKey, damage: Float) -> HitKnock? {
        WorldCalls(owner: self).forceKnockBack(target, damage: damage)
    }

    public var impulses: ImpulseRuntime? {
        WorldCalls(owner: self).impulses
    }

    public func adjustingForDifficulty(_ use: SkillUseEvent) -> SkillUseEvent {
        WorldCalls(owner: self).adjustingForDifficulty(use)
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
        WorldCalls(owner: self).playerWeapon()
    }

    public var bowZoomTimeScale: Float {
        WorldCalls(owner: self).bowZoomTimeScale
    }
}

extension CombatCoordinator {
    /// Answers the session's calls outside a frame step from the combat parts.
    struct WorldCalls {
        let owner: CombatCoordinator

        func applyHealthDamage(
            _ amount: Float, to target: ReferenceKey, attacker: ReferenceKey?
        ) -> Bool {
            owner.shared.damage
                .applyHealthDamage(amount, to: target, attacker: attacker)
        }

        func applyFall(height: Float, speed: Float, to actor: ReferenceKey) -> Float {
            owner.shared.damage.applyFall(height: height, speed: speed, to: actor)
        }

        func forceKnockBack(_ target: ReferenceKey, damage: Float) -> HitKnock? {
            owner.shared.damage.forceKnockBack(target, damage: damage)
        }

        func adjustingForDifficulty(_ use: SkillUseEvent) -> SkillUseEvent {
            owner.shared.damage.adjustingForDifficulty(use)
        }

        var projectileShooter: ProjectileShooter {
            owner.projectileWorld.projectileShooter
        }

        func projectileTargets() -> [MeleeTarget] {
            owner.projectileWorld.projectileTargets()
        }

        func sweepProjectile(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
            owner.projectileWorld.sweepProjectile(query)
        }

        func combatActor(key: ReferenceKey) -> CombatActorObservation? {
            owner.loopWorld.combatActor(key: key)
        }

        func engagedEnemy(playerFeet: SIMD3<Float>) -> CombatActorObservation? {
            owner.loopWorld.engagedEnemy(playerFeet: playerFeet)
        }

        func combatHostility(of key: ReferenceKey) -> ActorHostility {
            owner.loopWorld.combatHostility(of: key)
        }

        func raiseCombatEvent(_ name: String, on target: ReferenceKey?) -> Bool {
            owner.loopWorld.raiseCombatEvent(name, on: target)
        }

        func writeCombatVariable(_ value: BehaviorVariableValue, named name: String) {
            owner.loopWorld.writeCombatVariable(value, named: name)
        }

        func applyEnvironmentDamage(_ amount: Float, to target: ReferenceKey) -> Bool {
            guard amount > 0 else { return false }
            let shared = owner.shared
            let isPlayer = target == .player
            let scaled = DifficultyDamage.scaled(
                amount, attackerIsPlayer: !isPlayer, targetIsPlayer: isPlayer,
                multipliers: shared.damage.difficultyMultipliers
            )
            return scaled > 0 && shared.world.damageHealth(by: scaled, of: target)
        }

        func isInKillMove(_ key: ReferenceKey) -> Bool {
            owner.shared.world.isInKillMove(key)
        }

        func reactToPain(_ actor: ReferenceKey, cause: PainCause) -> Bool {
            let shared = owner.shared
            guard
                showsPain(actor),
                !shared.world.movement.isKnockedDown(actor),
                !shared.world.movement.isRagdolling(actor),
                shared.painWaits.react(actor, delay: shared.pain.delaySeconds)
            else { return false }
            let reaction = PainReaction(actor: actor, cause: cause, settings: shared.pain)
            shared.painReactions = Array(
                (shared.painReactions + [reaction]).suffix(CombatCoordinator.painReadoutLimit)
            )
            shared.pendingCommands.append(.painReaction(reaction))
            return true
        }

        /// An actor that is alive, at full AI detail, and not one that feels no pain. The
        /// player always has full AI detail; an NPC has it while it is resident.
        private func showsPain(_ actor: ReferenceKey) -> Bool {
            let world = owner.shared.world
            let isAwake = actor == .player
                || world.residentActor(key: actor)?.isDead == false
            return isAwake && (world.health(of: actor)?.current ?? 1) > 0
                && !world.feelsNoPain(actor)
        }

        var impulses: ImpulseRuntime? {
            owner.shared.explosions.impulses
        }

        func playerWeapon() -> Weapon? {
            owner.shared.gear.playerWeapon()
        }

        var bowZoomTimeScale: Float {
            owner.shared.gear.bowZoomTimeScale
        }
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
