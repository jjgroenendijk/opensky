// Each NPC fighter picks the weapon for the distance to its target: its melee weapon close
// in, its bow far out (docs/engine/combat-equipment.md).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime {
    /// One fixed step of every fighter's weapon choice. A swap puts the held weapon away
    /// first; the new one is equipped once it is away, and the draw step draws it.
    func stepWeaponChoices(world: any CombatLoopWorld) {
        let actors = Dictionary(
            world.combatActors().map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first }
        )
        let player = world.combatPlayer
        for key in weaponChoices.keys.sorted() where targets[key] == nil || actors[key] == nil {
            weaponChoices[key] = nil
        }
        for (key, targetKey) in targets.sorted(by: { $0.key < $1.key }) where key != .player {
            guard
                let actor = actors[key], !actor.isDead,
                activity(of: key) != .notFighting
            else {
                weaponChoices[key] = nil
                continue
            }
            var clock = weaponChoices[key] ?? CombatWeaponClock()
            defer { weaponChoices[key] = clock }
            if let item = clock.pending {
                if drawState(of: key) == .sheathed {
                    clock.pending = nil
                    if world.equipCombatWeapon(item, on: key) {
                        clock.held = 0
                        WeaponDrawGraph().writeHandTypes(of: key, world: world)
                    }
                }
                continue
            }
            guard clock.advance(by: Self.fixedStepSeconds) else { continue }
            let target: (feet: SIMD3<Float>, radius: Float)? = targetKey == player.key
                ? (player.feet, player.capsule.radius * player.scale)
                : actors[targetKey].map { ($0.feet, $0.capsule.radius * $0.scale) }
            guard let target else { continue }
            let style = styleTuning(of: key) ?? .neutral
            let options = world.combatCarriedWeapons(of: key).map {
                weaponOption($0, of: actor, style: style)
            }
            guard
                let best = CombatWeaponChoice.best(
                    options, distance: simd_distance(actor.feet, target.feet),
                    radii: actor.capsule.radius * actor.scale + target.radius
                ),
                !best.isEquipped
            else { continue }
            if drawState(of: key) == .sheathed {
                if world.equipCombatWeapon(best.item, on: key) {
                    clock.held = 0
                    WeaponDrawGraph().writeHandTypes(of: key, world: world)
                }
            } else {
                clock.pending = best.item
            }
        }
    }

    private func weaponOption(
        _ weapon: CombatCarriedWeapon, of actor: CombatActorObservation, style: CombatStyleTuning
    ) -> CombatWeaponOption {
        let range: (minimum: Float, maximum: Float)
        if weapon.isRanged {
            let archery = NPCArcheryRange(style: style, radius: 0)
            range = (archery.minimum, archery.longest)
        } else {
            let reach = MeleeSwing.reach(
                weapon: weapon.profile, settings: settings, actorScale: actor.scale,
                unarmedReach: actor.unarmedReach
            )
            range = (0, reach + CombatWeaponChoice.meleeRangeSlack)
        }
        return CombatWeaponOption(
            item: weapon.item, score: CombatWeaponChoice.baseScore(weapon, style: style),
            minimum: range.minimum, maximum: range.maximum, isEquipped: weapon.isEquipped
        )
    }
}
