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
    func combatGraphTook(_ event: String, on actor: ReferenceKey) -> Bool? {
        shared.world.movement.actorGraphHandled(event, on: actor)
    }

    struct WorldReads {
        let owner: CombatLoopWorldPart

        func combatBlock(of key: ReferenceKey) -> MeleeBlockKind? {
            owner.shared.strikes.meleeBlock(of: key)
        }

        func combatWearsShield(_ key: ReferenceKey) -> Bool {
            owner.shared.strikes.shieldRating(of: key) != nil
        }

        func combatLeftHandIsEmpty(_ key: ReferenceKey) -> Bool {
            let reads = owner.shared.world.gearReads
            return owner.shared.world.magic.readiedSpell(in: .left, of: key) == nil
                && reads.leftHand(of: key) == nil && !reads.equippedItems(of: key).contains {
                    reads.equipment?.occupancy(of: $0.item).hands.contains(.leftHand) == true
                }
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

        func combatBodyRadius(of key: ReferenceKey) -> Float {
            AttackTravel.radius(
                forwardHalfSize: owner.shared.world.flatHalfSize(of: key)?.y,
                scale: owner.combatActor(key: key)?.scale ?? 1
            )
        }

        func combatGraphIsAttackReady(_ actor: ReferenceKey) -> Bool? {
            owner.shared.world.movement.actorGraphVariable(
                named: CombatGraphNames.isAttackReady,
                on: actor
            )?.boolValue
        }

        func combatDrawClip(of actor: ReferenceKey, isSheathing: Bool) -> WeaponDrawClip {
            owner.drawClip(
                after: isSheathing ? CombatGraphNames.unequip : CombatGraphNames.weapEquip,
                of: actor
            )
        }

        func combatWeapon(of key: ReferenceKey) -> MeleeWeaponProfile {
            if let weapon = ActorReads(owner: owner).handWeapon(of: key, \.right) {
                return weapon
            }
            return owner.shared.world.magic.readiedSpell(in: .right, of: key) == nil
                ? .unarmed : .readiedSpell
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

        func turnCombatActor(
            _ actor: CombatActorObservation, toward point: SIMD3<Float>, as turn: CombatTurn
        ) {
            let offset = point - actor.feet
            guard offset.x != 0 || offset.y != 0 else { return }
            owner.shared.world.movement.turnActor(
                actor.key, toHeading: atan2f(offset.x, offset.y), as: turn
            )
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

        func damageCombatDestructible(_ object: ReferenceKey, amount: Float) {
            owner.shared.world.movement.damageDestructible(object, amount: amount, by: nil)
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
            owner.shared.world.movement.packageIgnoresCombat(key)
        }

        func combatIsHeldOut(_ key: ReferenceKey) -> Bool {
            let world = owner.shared.world
            return world.movement.isAIDisabled(key) || world.movement.isKnockedDown(key)
                || world.isInKillMove(key)
        }
    }
}
