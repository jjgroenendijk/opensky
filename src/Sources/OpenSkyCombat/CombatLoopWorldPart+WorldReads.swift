// The combat world reads and writes whose bodies reach the strike, perk, melee, gear,
// impulse, and casting state, so the world part itself only forwards to them.

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopWorldPart {
    struct WorldReads {
        let owner: CombatLoopWorldPart

        func combatBlock(of key: ReferenceKey) -> MeleeBlockKind? {
            owner.shared.strikes.meleeBlock(of: key)
        }

        func combatWearsShield(_ key: ReferenceKey) -> Bool {
            owner.shared.strikes.shieldRating(of: key) != nil
        }

        func combatShieldRating(of key: ReferenceKey) -> Float? {
            owner.shared.strikes.shieldRating(of: key)
        }

        func combatPlayerMelee() -> CombatPlayerMelee? {
            guard let melee = owner.shared.melee else { return nil }
            return CombatPlayerMelee(
                phase: melee.state.attackPhase, kind: melee.strikeKind, weapon: melee.weapon
            )
        }

        func combatBlockMultiplier(of key: ReferenceKey) -> Float {
            owner.shared.perks.blockMultiplier(of: key)
        }

        func applyCombatBlockStamina(_ damage: MeleeDamageResult, to blocker: ReferenceKey) {
            owner.shared.strikes.applyBlockStamina(damage, to: blocker)
        }

        func combatStrike(_ blow: CombatBlow, on target: ReferenceKey) -> WeaponStrike {
            owner.shared.strikes.strike(blow, on: target)
        }

        func applyCombatHitSpell(_ blow: CombatBlow, on target: ReferenceKey) {
            owner.shared.perks.applyPerkHitSpell(blow, on: target)
        }

        func applyCombatSwingSpell(_ blow: CombatBlow, at target: ReferenceKey) {
            owner.shared.perks.applyPerkSwingSpell(blow, at: target)
        }

        func combatStamina(of key: ReferenceKey) -> Float? {
            guard let index = ActorValueIdentity.index(named: "Stamina") else { return nil }
            return owner.shared.world.actorValues(of: key)?(index)
        }

        func knockDownCombatTarget(
            _ target: ReferenceKey, from source: SIMD3<Float>, magnitude: Float, staggerMult: Float
        ) {
            let explosions = owner.shared.explosions
            explosions.impulses?.world?.knockDown(
                target, from: source, magnitude: magnitude, staggerMult: staggerMult
            )
        }

        func combatHealthFraction(of key: ReferenceKey) -> Float {
            guard let health = owner.shared.world.health(of: key) else { return 1 }
            return CombatCore.healthFraction(current: health.current, maximum: health.maximum)
        }

        func equipCombatWeapon(_ item: FormID, on key: ReferenceKey) -> Bool {
            owner.shared.world.gearReads.equipWeapon(item, on: key)
        }

        func combatBodyRadius(of key: ReferenceKey) -> Float {
            AttackTravel.radius(
                forwardHalfSize: owner.shared.world.flatHalfSize(of: key)?.y,
                scale: owner.combatActor(key: key)?.scale ?? 1
            )
        }

        func combatCasting(of key: ReferenceKey) -> CombatCastingProfile {
            guard
                owner.shared.allowsActorCasting,
                let facts = owner.shared.world.castingFacts(of: key) else { return .none }
            guard owner.shared.scriptSpellWaits[key] != nil
            else { return CombatCore.castingProfile(facts) }
            return CombatCore.castingProfile(CombatCastingFacts(
                magicka: facts.magicka,
                spells: facts.spells.filter { $0.option.scriptDelay == nil },
                shouts: facts.shouts
            ))
        }

        func combatGraphIsAttackReady(_ actor: ReferenceKey) -> Bool? {
            owner.shared.world.movement.actorGraphVariable(
                named: CombatGraphNames.isAttackReady,
                on: actor
            )?.boolValue
        }

        /// The graph's own flag tells whether the clip still plays after it was taken.
        func combatDrawClip(of actor: ReferenceKey, isSheathing: Bool) -> NPCDrawClip {
            let graph = owner.shared.world.movement
            let flag = isSheathing ? CombatGraphNames.isUnequipping : CombatGraphNames.isEquipping
            guard let plays = graph.actorGraphVariable(named: flag, on: actor) else {
                return .missing
            }
            let event = isSheathing ? CombatGraphNames.unequip : CombatGraphNames.weapEquip
            guard let isTaken = graph.actorGraphHandled(event, on: actor) else { return .playing }
            return isTaken && plays.boolValue ? .playing : .refused
        }

        func combatBlockSkill(of key: ReferenceKey) -> Float {
            owner.shared.strikes.combatBlockSkill(of: key)
        }

        func combatWeapon(of key: ReferenceKey) -> MeleeWeaponProfile {
            ActorReads(owner: owner).handWeapon(of: key, \.right) ?? .unarmed
        }

        func moveCombatActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> Bool {
            owner.shared.world.movement.moveActor(key, to: point)
        }

        func moveCombatActor(
            _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?
        ) -> Bool {
            owner.shared.world.movement.moveActor(key, to: point, pace: pace)
        }

        func turnCombatActor(_ key: ReferenceKey, toward point: SIMD3<Float>) {
            owner.shared.world.movement.faceActor(key, toward: point)
        }

        func lookCombatActor(_ key: ReferenceKey, at target: ReferenceKey?, seconds: Float?) {
            owner.shared.world.movement.lookActor(key, at: target, seconds: seconds)
        }

        func stopCombatMovement(of key: ReferenceKey) {
            owner.shared.world.movement.stopActor(key)
        }

        func resumeCombatPackage(for key: ReferenceKey) {
            owner.shared.world.movement.resumePackage(for: key)
        }

        func combatDestructibles(within radius: Float, of center: SIMD3<Float>) -> [MeleeTarget] {
            owner.shared.world.movement.destructibleObjects(within: radius, of: center)
        }

        func damageCombatDestructible(_ object: ReferenceKey, amount: Float) {
            owner.shared.world.movement.damageDestructible(object, amount: amount)
        }

        func writeCombatActorVariable(
            _ value: BehaviorVariableValue, named name: String, on actor: ReferenceKey
        ) {
            owner.shared.world.movement.writeActorGraphVariable(value, named: name, on: actor)
        }

        func combatActorVariable(
            named name: String,
            on actor: ReferenceKey
        ) -> BehaviorVariableValue? {
            owner.shared.world.movement.actorGraphVariable(named: name, on: actor)
        }

        func combatPackageWeaponDrawnActors() -> Set<ReferenceKey> {
            owner.shared.world.movement.packageWeaponDrawnActors()
        }

        func combatIgnoredByPackage(_ key: ReferenceKey) -> Bool {
            let world = owner.shared.world
            return world.movement.packageIgnoresCombat(key) || world.movement.isKnockedDown(key)
                || world.isInKillMove(key)
        }
    }
}
