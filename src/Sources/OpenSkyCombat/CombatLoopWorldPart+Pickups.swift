// The weapons a fighter could pick up, over the session's port.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopWorldPart {
    var combatPickups: any CombatPickupWorld {
        SessionPickups(owner: self)
    }

    struct SessionPickups: CombatPickupWorld {
        unowned let owner: CombatLoopWorldPart

        private var port: any CombatPickupPort {
            owner.shared.world.pickups
        }

        func found(
            by actor: CombatActorObservation, within reach: Float, against target: ReferenceKey
        ) -> [CombatFoundWeapon] {
            let equipment = CombatEquipmentReads(owner: owner)
            let magic = CombatMagicItemReads(
                owner: owner, pair: CombatMagicPair(caster: actor.key, target: target)
            )
            return port.weapons(near: actor.feet, within: reach, for: actor.key)
                .compactMap { place in
                    if let weapon = equipment.found(place, by: actor.key) {
                        return CombatFoundWeapon(place: place, gear: .weapon(weapon))
                    }
                    guard
                        let source = port.staff(place.item, of: actor.key),
                        let staff = magic.found(source)
                    else { return nil }
                    return CombatFoundWeapon(place: place, gear: .staff(staff))
                }
        }

        /// An actor without any Confidence picks up nothing.
        func mayPickUp(_ key: ReferenceKey) -> Bool {
            let confidence = owner.shared.world
                .actorValues(of: key)?(CombatLoopWorldPart.confidenceIndex) ?? 0
            return confidence > 0 && port.mayPickUp(key)
        }

        func walkLength(of key: ReferenceKey, _ walk: CombatWalk) -> Float? {
            port.walkLength(of: key, walk)
        }

        func isThere(_ goal: CombatPickupGoal) -> Bool {
            port.isThere(goal)
        }

        func play(_ goal: CombatPickupGoal, by key: ReferenceKey) -> CombatPickupClip {
            port.play(goal, by: key)
        }

        func take(
            _ goal: CombatPickupGoal, by key: ReferenceKey, asTeammate: Bool
        ) -> CombatPickupTake {
            port.take(goal, by: key, asTeammate: asTeammate)
        }
    }
}
