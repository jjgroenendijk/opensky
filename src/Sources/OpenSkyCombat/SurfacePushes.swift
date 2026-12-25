// The push a melee weapon gives a loose object
// (docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPhysics
import simd

extension CombatShared {
    @MainActor
    struct SurfacePushes {
        let shared: CombatShared

        /// Only this event stores the places, so a clip without it uses those of an earlier
        /// swing.
        func noteGrips(of attacker: ReferenceKey) {
            for hand in [MeleeStrikeHand.right, .left] {
                shared.grips[attacker, default: [:]][hand] = grip(of: attacker, hand: hand)
            }
        }

        /// Pushes the loose object at `hit` the way the weapon's grip moved.
        func push(_ swing: SurfaceSwing, struck hit: ShapeSweepHit) {
            let impulses = shared.explosions.impulses
            guard
                let world = impulses?.world,
                let before = shared.grips[swing.attacker]?[swing.hand],
                let now = grip(of: swing.attacker, hand: swing.hand),
                let body = world.impulseBodies().first(where: { $0.reference == hit.reference }),
                let push = GameplayImpulse.swing(
                    weaponWeight: weight(of: swing), grip: (before, now),
                    point: hit.position, body: body
                )
            else { return }
            world.applyBodyImpulse(push)
            impulses?.record(.push(body.key, impulse: simd_length(push.linear), cause: .melee))
        }

        /// A bash counts the item in the left hand, else the one in the right.
        private func weight(of swing: SurfaceSwing) -> Float {
            guard swing.isBash else { return swing.weapon.weight }
            let part = CombatLoopWorldPart(shared: shared)
            return shieldOrTorch(of: swing.attacker)?.weight
                ?? part.combatLeftWeapon(of: swing.attacker)?.weight ?? swing.weapon.weight
        }

        private func shieldOrTorch(of key: ReferenceKey) -> ItemDefinition? {
            guard let items = shared.items else { return nil }
            let gear = shared.world.gearReads
            let held = shared.strikes.shieldArmor(of: key)?.formID
                ?? gear.equippedItems(of: key).map(\.item).first {
                    items.weapon($0) == nil && items.armor[$0.rawValue] == nil
                        && gear.equipment?.occupancy(of: $0).hands.contains(.leftHand) == true
                }
            return held.flatMap { items.definitions[$0.rawValue] }
        }

        private func grip(of attacker: ReferenceKey, hand: MeleeStrikeHand) -> SIMD3<Float>? {
            shared.world.launchNodePoint(of: attacker, named: NPCLaunchNode.weapon(in: hand))
        }
    }
}
