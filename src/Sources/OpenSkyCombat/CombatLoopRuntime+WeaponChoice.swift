// Each NPC fighter picks the weapon for the distance to its target: its melee weapon close
// in, its bow far out (docs/skyrim/combat/equipment.md).

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime.WeaponReadiness {
    /// One fixed step of every fighter's weapon choice. A swap puts the held weapon away
    /// first; the new one is equipped once it is away, and the draw step draws it.
    func stepWeaponChoices(world: any CombatLoopWorld) {
        let actors = Dictionary(
            world.combatActors().map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first }
        )
        let player = world.combatPlayer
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
            defer { owner.weaponChoices[key] = clock }
            if let item = clock.pending {
                if owner.drawState(of: key) == .sheathed {
                    clock.pending = nil
                    if world.equipCombatWeapon(item, on: key) {
                        clock.held = 0
                        WeaponDrawGraph().writeHandTypes(of: key, world: world)
                    }
                }
                continue
            }
            guard clock.advance(by: CombatLoopRuntime.fixedStepSeconds) else { continue }
            let target: (feet: SIMD3<Float>, radius: Float)? = targetKey == player.key
                ? (player.feet, player.capsule.radius * player.scale)
                : actors[targetKey].map { ($0.feet, $0.capsule.radius * $0.scale) }
            guard let target else { continue }
            let style = owner.styleTuning(of: key) ?? .neutral
            let options = world.combatCarriedWeapons(of: key).map {
                weaponOption($0, of: actor, style: style)
            }
            guard
                let best = CombatWeaponChoice.best(
                    options, distance: simd_distance(actor.feet, target.feet),
                    radii: actor.capsule.radius * actor.scale + target.radius,
                    unreachable: owner.unreachableDistance(of: key, toward: targetKey)
                ),
                !best.isEquipped
            else { continue }
            if owner.drawState(of: key) == .sheathed {
                if world.equipCombatWeapon(best.item, on: key) {
                    clock.held = 0
                    WeaponDrawGraph().writeHandTypes(of: key, world: world)
                }
            } else {
                clock.pending = best.item
            }
        }
    }

    /// An actor that runs no graph never waits.
    private func allowsEquip(_ key: ReferenceKey, world: any CombatLoopWorld) -> Bool {
        world.combatActorVariable(named: CombatGraphNames.isEquipAllowed, on: key)?.boolValue
            ?? true
    }

    func weaponOption(
        _ weapon: CombatCarriedWeapon, of actor: CombatActorObservation, style: CombatStyleTuning
    ) -> CombatWeaponOption {
        let range: (minimum: Float, maximum: Float)
        let struck: Float
        if weapon.isRanged {
            let archery = NPCArcheryRange(style: style, radius: 0)
            range = (archery.minimum, archery.longest)
            struck = archery.longest
        } else {
            let reach = MeleeSwing.reach(
                weapon: weapon.profile, settings: owner.settings, actorScale: actor.scale,
                unarmedReach: actor.unarmedReach
            )
            range = (0, reach + CombatWeaponChoice.meleeRangeSlack)
            struck = reach
        }
        return CombatWeaponOption(
            item: weapon.item, score: CombatWeaponChoice.baseScore(weapon, style: style),
            minimum: range.minimum, maximum: range.maximum, isEquipped: weapon.isEquipped,
            reach: struck
        )
    }
}
