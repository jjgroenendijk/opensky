// Each NPC fighter picks what its hands hold for the distance to its target: a sword and a
// shield close in, its bow far out (docs/skyrim/combat/equipment.md).

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime.WeaponReadiness {
    /// One fixed step of every fighter's equipment choice. A new set is equipped at once. With
    /// the weapon out, the graph plays the change and nothing is put away.
    func stepWeaponChoices(
        among actors: [ReferenceKey: CombatActorObservation], world: any CombatLoopWorld
    ) {
        for key in owner.weaponChoices.keys
            where owner.targets[key] == nil || actors[key] == nil
        {
            owner.weaponChoices[key] = nil
        }
        let targets = owner.targets
        for key in owner.choiceOrder.sorted(Array(targets.keys)) where key != .player {
            guard
                let targetKey = targets[key],
                let actor = actors[key], !actor.isDead,
                owner.activity(of: key) != .notFighting
            else {
                owner.weaponChoices[key] = nil
                continue
            }
            guard allowsEquip(key, world: world), !world.combatIsInKillMove(key) else { continue }
            var clock = owner.weaponChoices[key] ?? CombatWeaponClock()
            if
                clock.advance(by: CombatLoopRuntime.fixedStepSeconds),
                let target = target(targetKey, among: actors, world: world)
            {
                choose(for: actor, against: target, clock: &clock, world: world)
            }
            owner.weaponChoices[key] = clock
        }
    }

    /// Works out both sets and starts the change to the one to use now.
    private func choose(
        for actor: CombatActorObservation, against target: ChoiceTarget,
        clock: inout CombatWeaponClock, world: any CombatLoopWorld
    ) {
        let facts = world.combatEquipment(of: actor.key)
        clock.leftHandFirst = facts.leftHandFirst
        let entries = CombatEquipmentList.entries(
            of: facts, style: owner.styleTuning(of: actor.key) ?? .neutral,
            flees: owner.machines[actor.key]?.phase == .fleeing,
            measures: CombatEquipmentMeasures(
                reach: { reach(of: $0, actor: actor) }, shot: { range(of: $0, held: actor) }
            )
        )
        let situation = CombatEquipmentSituation(
            distance: simd_distance(actor.feet, target.feet),
            distanceSoon: owner.archers.distanceSoon(
                from: (actor.key, actor.feet), to: (target.key, target.feet)
            ),
            radii: actor.capsule.radius * actor.scale + target.radius,
            targetRange: target.range,
            unreachable: owner.unreachableDistance(of: actor.key, toward: target.key)
        )
        let useNow = CombatEquipmentChoice.useNow(entries, situation: situation, budgets: [:])
        clock.sets = CombatEquipmentSets(
            ideal: CombatEquipmentSetMeasure(
                of: CombatEquipmentChoice.ideal(entries, budgets: [:]), in: entries,
                distanceLimit: 0
            ),
            useNow: CombatEquipmentSetMeasure(
                of: useNow, in: entries, distanceLimit: situation.distanceLimit
            ),
            radii: situation.radii, targetRange: situation.targetRange
        )
        let held = CombatHeldSet(held: facts)
        let chosen = held.changing(clock.freeHands, to: CombatHeldSet(useNow, over: held))
        clock.bow = facts.weapons.first { $0.isRanged && $0.item == chosen.right }
        guard chosen != held else { return }
        // A refused change also starts the hold time, so it is not asked for again at once.
        clock.noteChange(of: chosen.changedHands(from: held))
        if world.holdCombatSet(chosen, on: actor.key) {
            showChange(of: actor.key, world: world)
        }
    }

    /// Writes the hand types, and plays the change when the weapon is out.
    private func showChange(of key: ReferenceKey, world: any CombatLoopWorld) {
        let graph = CombatLoopRuntime.WeaponReadiness.WeaponDrawGraph()
        let isOut = owner.drawState(of: key)?.isWeaponInHand == true
        let hands = graph.handTypes(of: key, world: world)
        owner.replacedHands[key]?.note(
            left: hands.left ?? .handToHand, right: hands.right, isOut: isOut
        )
        graph.writeHandTypes(of: key, world: world)
        // Force Equip shows a change of what the drawn hands hold.
        guard isOut, let event = world.combatActionEvent("ActionForceEquip", of: key)
        else { return }
        world.raiseCombatEvent(event, on: key)
        owner.replacedHands[key]?.equipChangeSent()
    }

    /// An actor that runs no graph never waits.
    private func allowsEquip(_ key: ReferenceKey, world: any CombatLoopWorld) -> Bool {
        world.combatActorVariable(named: CombatGraphNames.isEquipAllowed, on: key)?.boolValue
            ?? true
    }

    // MARK: - The target

    private struct ChoiceTarget {
        let key: ReferenceKey
        let feet: SIMD3<Float>
        let radius: Float
        let range: Float
    }

    private func target(
        _ key: ReferenceKey, among actors: [ReferenceKey: CombatActorObservation],
        world: any CombatLoopWorld
    ) -> ChoiceTarget? {
        let weapon = world.combatWeapon(of: key)
        let player = world.combatPlayer
        if key == player.key {
            return ChoiceTarget(
                key: key, feet: player.feet, radius: player.capsule.radius * player.scale,
                range: longestStrike(weapon, scale: player.scale, unarmed: player.unarmedReach)
            )
        }
        return actors[key].map {
            ChoiceTarget(
                key: key, feet: $0.feet, radius: $0.capsule.radius * $0.scale,
                range: longestStrike(weapon, scale: $0.scale, unarmed: $0.unarmedReach)
            )
        }
    }

    // MARK: - Ranges

    private func longestStrike(
        _ weapon: MeleeWeaponProfile, scale: Float, unarmed: Float?
    ) -> Float {
        switch weapon.handType {
        case .bow, .crossbow, .staff, .spell: NPCArcheryRange(style: .neutral, radius: 0).longest
        default:
            MeleeSwing.reach(
                weapon: weapon, settings: owner.settings, actorScale: scale, unarmedReach: unarmed
            )
        }
    }

    func reach(of weapon: MeleeWeaponProfile, actor: CombatActorObservation) -> Float {
        longestStrike(weapon, scale: actor.scale, unarmed: actor.unarmedReach)
    }

    /// The distances `actor` can use `weapon` at.
    func range(
        of weapon: CombatCarriedWeapon, held actor: CombatActorObservation
    ) -> CombatEquipmentRange {
        guard weapon.isRanged else {
            return .melee(reach: reach(of: weapon.profile, actor: actor))
        }
        let shot = NPCArcheryRange(
            style: .neutral, radius: 0, ballisticRange: weapon.ballisticRange,
            blastRadius: weapon.blastRadius
        )
        return .ranged(minimum: shot.minimum, maximum: shot.longest)
    }
}
