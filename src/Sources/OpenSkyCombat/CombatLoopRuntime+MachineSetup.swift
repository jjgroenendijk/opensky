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
            CombatBehaviorMachine(
                settings: settings(for: key), seed: CombatBehaviorSeed.seed(for: key)
            )
        }

        /// Gives a running machine the style and shield its fighter has now.
        func retune(_ box: CombatMachineBox, of key: ReferenceKey) {
            guard box.machine.retuneIsDue(after: CombatLoopRuntime.fixedStepSeconds)
            else { return }
            // Read first: the world may ask for this machine's phase meanwhile.
            let tuned = settings(for: key)
            box.machine.settings = tuned
        }

        private func settings(for key: ReferenceKey) -> CombatBehaviorSettings {
            let tuning = owner.styleTuning(of: key)
            // The approach radii count the group themselves, so they take the style as it is.
            var pressing = tuning
            if let tuning, let world = owner.world {
                pressing?.offensiveMultiplier *= CombatLoopRuntime.BehaviorInputReads(owner: owner)
                    .groupShare(of: key, style: tuning, world: world)
            }
            var tuned = owner.behaviorSettings.tuned(by: pressing)
            if owner.world?.combatWearsShield(key) == false {
                tuned.blockChance *= max(0, owner.combatAI.blockChanceWeaponMult)
                tuned.blockLoop?.blockChance *= max(0, owner.combatAI.blockChanceWeaponMult)
            }
            return owner.combatAI.applyingFlee(
                to: owner.applyingGameSettings ? owner.combatAI
                    .applyingRanges(to: tuned, tuning: tuning) : tuned,
                interior: owner.world?.combatInInterior ?? false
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

nonisolated extension CombatBehaviorMachine {
    /// A changed combat style acts within this time
    /// (docs/skyrim/formats/combat-style.md#actors).
    static let retuneSeconds: Float = 0.25

    mutating func retuneIsDue(after seconds: Float) -> Bool {
        untilRetune -= seconds
        guard untilRetune <= 0 else { return false }
        untilRetune = Self.retuneSeconds
        return true
    }
}
