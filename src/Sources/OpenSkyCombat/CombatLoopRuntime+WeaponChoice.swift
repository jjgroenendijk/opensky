// Each NPC fighter picks what its hands hold for the distance to its target: a sword and a
// shield close in, its bow far out (docs/skyrim/combat/equipment.md).

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime.WeaponReadiness {
    /// One fixed step of every fighter's equipment choice. A change puts the held weapon away
    /// first; the new set is equipped once it is away, and the draw step draws it.
    func stepWeaponChoices(world: any CombatLoopWorld) {
        let actors = Dictionary(
            world.combatActors().map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first }
        )
        for key in owner.weaponChoices.keys.sorted()
            where owner.targets[key] == nil || actors[key] == nil
        {
            owner.weaponChoices[key] = nil
        }
        for (key, targetKey) in owner.targets.sorted(by: { $0.key < $1.key }) where key != .player {
            guard
                let actor = actors[key], !actor.isDead,
                owner.activity(of: key) != .notFighting
            else {
                owner.weaponChoices[key] = nil
                continue
            }
            guard allowsEquip(key, world: world) else { continue }
            var clock = owner.weaponChoices[key] ?? CombatWeaponClock()
            if let chosen = clock.pending {
                if owner.drawState(of: key) == .sheathed {
                    clock.pending = nil
                    hold(chosen, on: key, clock: &clock, world: world)
                }
            } else if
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
        let entries = CombatEquipmentList.entries(
            of: facts, style: owner.styleTuning(of: actor.key) ?? .neutral,
            flees: owner.behaviors[actor.key]?.phase == .fleeing,
            measures: CombatEquipmentMeasures(
                reach: { reach(of: $0, actor: actor) }, shot: { range(of: $0, held: actor) }
            )
        )
        let situation = CombatEquipmentSituation(
            distance: simd_distance(actor.feet, target.feet),
            radii: actor.capsule.radius * actor.scale + target.radius,
            targetRange: target.range,
            unreachable: owner.unreachableDistance(of: actor.key, toward: target.key)
        )
        clock.ideal = CombatEquipmentChoice.ideal(entries, budgets: [:])
        clock.targetRange = target.range
        let held = CombatHeldSet(held: facts)
        let chosen = held.changing(clock.freeHands, to: CombatHeldSet(
            CombatEquipmentChoice.useNow(entries, situation: situation, budgets: [:])
        ))
        guard chosen != held else { return }
        if owner.drawState(of: actor.key) == .sheathed {
            hold(chosen, on: actor.key, clock: &clock, world: world)
        } else {
            clock.pending = chosen
        }
    }

    /// A refused change also starts the hold time, so it is not asked for again at once.
    private func hold(
        _ chosen: CombatHeldSet, on key: ReferenceKey, clock: inout CombatWeaponClock,
        world: any CombatLoopWorld
    ) {
        let held = CombatHeldSet(held: world.combatEquipment(of: key))
        clock.noteChange(of: chosen.changedHands(from: held))
        if world.holdCombatSet(chosen, on: key) {
            CombatLoopRuntime.WeaponDrawGraph().writeHandTypes(of: key, world: world)
        }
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
        weapon.handType == .bow || weapon.handType == .crossbow
            ? NPCArcheryRange(style: .neutral, radius: 0).longest
            : MeleeSwing.reach(
                weapon: weapon, settings: owner.settings, actorScale: scale, unarmedReach: unarmed
            )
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
            style: .neutral, radius: 0, ballisticRange: weapon.ballisticRange
        )
        return .ranged(minimum: shot.minimum, maximum: shot.longest)
    }
}
