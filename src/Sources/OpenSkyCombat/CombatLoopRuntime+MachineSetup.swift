// A new behaviour machine tuned by the actor's combat style, and the place it holds.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

extension CombatLoopRuntime {
    struct MachineSetup {
        let owner: CombatLoopRuntime

        func makeMachine(for key: ReferenceKey) -> CombatBehaviorMachine {
            let tuning = owner.styleTuning(of: key)
            var tuned = owner.behaviorSettings.tuned(by: tuning)
            if owner.world?.combatWearsShield(key) == false {
                tuned.blockChance *= max(0, owner.combatAI.blockChanceWeaponMult)
                tuned.blockLoop?.blockChance *= max(0, owner.combatAI.blockChanceWeaponMult)
            }
            return CombatBehaviorMachine(
                settings: owner.combatAI.applyingFlee(
                    to: owner.applyingGameSettings ? owner.combatAI
                        .applyingRanges(to: tuned, tuning: tuning) : tuned,
                    interior: owner.world?.combatInInterior ?? false
                ),
                seed: CombatBehaviorSeed.seed(for: key)
            )
        }

        func placeDegrees(of key: ReferenceKey) -> Float? {
            guard
                let target = owner.targets[key],
                let arc = owner.places[target]?.arcs[key] else { return nil }
            return arc.centre * 180 / .pi
        }
    }
}
