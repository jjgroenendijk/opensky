// The world of the player's melee runtime. Each answer reads a combat part, a
// `CombatCore` rule, or one `CombatWorld` member.

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyWorldState
import simd

/// What the melee runtime reads and changes, over the shared combat state.
final class CombatMeleeWorldPart: CombatSharedPart, MeleeCombatWorld {
    var meleeAttacker: MeleeAttacker {
        var attacker = shared.meleeAttacker
        attacker.bodyRadius = bodyRadius(of: attacker.key, scale: attacker.scale)
        attacker.isMounted = shared.world.playerMount != nil
        return attacker
    }

    func meleeDrawClip(after event: String) -> WeaponDrawClip {
        drawClip(after: event, of: .player)
    }

    func meleeGraphTook(_ event: String) -> Bool? {
        shared.world.movement.actorGraphHandled(event, on: .player)
    }

    func meleeAttackMultiplier(handType: CombatHandType) -> Float {
        guard let values = shared.world.actorValues(of: .player) else { return 1 }
        return CombatFortifyBonus.melee(handType: handType, reading: values)
    }

    func meleeTargets() -> [MeleeTarget] {
        let mount = shared.world.playerMount
        return shared.world.residentActors().compactMap { actor in
            guard actor.key != mount, !shared.damage.isEthereal(actor.key) else { return nil }
            var target = MeleeTarget(key: actor.key, feet: actor.feet)
            target.bodyRadius = bodyRadius(of: actor.key, scale: actor.scale)
            target.isDead = actor.isDead
            target.isSwimming = actor.isSwimming
            return target
        }
    }

    func meleeHasClearLine(to target: MeleeTarget) -> Bool {
        let attacker = shared.meleeAttacker
        let start = MeleeTarget(
            key: attacker.key, feet: attacker.feet, capsule: attacker.capsule
        ).segment.second
        let offset = target.segment.second - start
        let length = simd_length(offset)
        guard length > 1 else { return true }
        let direction = offset / length
        let movement = shared.world.movement
        return movement.sweep(.sphere(
            center: start, radius: 1, direction: direction, maximumDistance: length
        )) == nil && movement.groundHit(from: start, along: direction, within: length) == nil
    }

    private func bodyRadius(of key: ReferenceKey, scale: Float) -> Float {
        AttackTravel.radius(forwardHalfSize: shared.world.flatHalfSize(of: key)?.y, scale: scale)
    }

    var meleeView: (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        guard let shooter = shared.world.playerShooter else { return nil }
        guard !shooter.isFirstPerson else { return (shooter.origin, shooter.aim) }
        let attacker = shared.meleeAttacker
        let eyes = SIMD3(0, 0, attacker.capsule.eyeHeight)
        return (attacker.feet + eyes, shooter.aim)
    }

    func damageMeleeDestructible(_ object: ReferenceKey, amount: Float) {
        shared.world.movement.damageDestructible(object, amount: amount, by: .player)
    }

    func meleeBlock(of target: ReferenceKey) -> MeleeBlockKind? {
        shared.strikes.meleeBlock(of: target)
    }

    func meleeBlockGear(of target: ReferenceKey) -> MeleeBlockGear {
        let shield = shared.strikes.shieldArmor(of: target)
        return MeleeBlockGear(
            wearsShield: shield != nil,
            shieldMaterial: shield?.details.alternateBlockMaterial,
            weaponMaterial: CombatLoopWorldPart(shared: shared).combatWeapon(of: target)
                .blockMaterial
        )
    }

    func meleeHitFacts(
        on target: ReferenceKey, event: String, weaponStagger: Float
    ) -> HitReactionFacts {
        shared.strikes.hitFacts(
            attacker: .player, target: target, event: event, weaponStagger: weaponStagger
        )
    }

    func noteHitReaction(_ report: HitReactionReport) {
        shared.note(report)
    }

    func meleeBlockSkill(of target: ReferenceKey) -> Float {
        shared.strikes.combatBlockSkill(of: target)
    }

    func meleeBlockMultiplier(of target: ReferenceKey) -> Float {
        shared.perks.blockMultiplier(of: target)
    }

    func meleeStrike(_ blow: CombatBlow, on target: ReferenceKey) -> WeaponStrike {
        shared.strikes.strike(blow, on: target)
    }

    func reportMeleeStrike(
        _ strike: WeaponStrike, blow: CombatBlow, on target: ReferenceKey
    ) {
        let strikes = shared.strikes
        strikes.reportSneakAttack(strike, ranged: false)
        strikes.countCriticalStats(strike, blow: blow, on: target)
        strikes.reportCriticalStrike(strike, blow: blow, on: target)
    }

    func meleeResolvedWeapon(_ weapon: FormID?) -> ResolvedFormID? {
        shared.items?.conditionSubject(of: weapon)?.id
    }

    func meleeSweeps(_ blow: CombatBlow) -> Bool {
        shared.perks.perkSweeps(blow)
    }

    func applyMeleeHitSpell(_ blow: CombatBlow, on target: ReferenceKey) {
        shared.perks.applyPerkHitSpell(blow, on: target)
    }

    func meleePowerAttackStamina(_ cost: Float, weapon: FormID?) -> Float {
        shared.perks.powerAttackStamina(cost, weapon: weapon)
    }

    func meleeAttackData(event: String) -> RaceAttack.Properties? {
        shared.world.attackData(of: .player, event: event)
    }

    func applyBlockStamina(_ damage: MeleeDamageResult, to blocker: ReferenceKey) {
        shared.strikes.applyBlockStamina(damage, to: blocker)
    }

    func payMeleeStamina(_ cost: Float) -> Bool {
        shared.strikes.payMeleeStamina(cost)
    }

    func canPowerBash() -> Bool {
        shared.strikes.canPowerBash()
    }

    func meleeBashSource() -> (blockSkill: Float, shieldRating: Float?) {
        shared.strikes.meleeBashSource()
    }

    func meleeShieldBashImpactDataSet() -> FormID? {
        shared.strikes.shieldArmor(of: .player)?.details.bashImpactDataSet
    }

    /// The player's own swing: the melee runtime only ever swings for the player.
    @discardableResult
    func applyMeleeDamage(_ amount: Float, to target: ReferenceKey) -> Bool {
        landMeleeDamage(amount, to: target, at: nil)
    }

    @discardableResult
    func applyMeleeDamage(
        _ amount: Float,
        to target: ReferenceKey,
        at point: SIMD3<Float>
    ) -> Bool {
        landMeleeDamage(amount, to: target, at: point)
    }

    private func landMeleeDamage(
        _ amount: Float, to target: ReferenceKey, at point: SIMD3<Float>?
    ) -> Bool {
        shared.damage.applyHealthDamage(
            amount, to: target, attacker: meleeAttacker.key, kind: .melee,
            weapon: shared.melee?.landingWeapon, at: point,
            hand: shared.melee?.landingHand ?? .right,
            isBash: shared.melee?.strikeKind.isBash ?? false
        )
    }

    func playMeleeImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>) {
        shared.pendingCommands.append(.playImpact(impact, at: position))
    }

    @discardableResult
    func startMeleeKillMove(on target: ReferenceKey, damage: Float, action: String) -> Bool {
        shared.damage.startMeleeKillMove(on: target, damage: damage, action: action)
    }
}

extension CombatMeleeWorldPart {
    func makeRuntime(_ data: CombatSessionData) -> MeleeCombatRuntime {
        let runtime = MeleeCombatRuntime(settings: data.combat, world: self)
        runtime.impacts = data.impacts
        runtime.powerAttacks = data.powerAttacks
        runtime.skillUses = data.skillUses
        runtime.staggers = data.staggers
        return runtime
    }
}
