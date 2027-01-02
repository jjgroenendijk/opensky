// Actors that are dead when they load: by their record, or since they were loaded last
// (docs/skyrim/formats/placed-references.md#how-the-game-uses-the-reference-extras).

import OpenSkyActorsInterface
import OpenSkyWorldState

extension RagdollCoordinator {
    /// An actor placed dead loads dead without death events. Every dead actor loads as a
    /// ragdoll. The record's pose counts until the corpse came to rest in a place of its own.
    func applyPlacedDeaths(runtime: RagdollRuntime) {
        let residents = world.ragdollResidents
        placedDeathsApplied.formIntersection(residents.map(\.key))
        for resident in residents where !placedDeathsApplied.contains(resident.key) {
            let key = resident.key
            let placed = world.placedDeath(of: key)
            var state = store.component(ActorDeathState.self, for: key)
            guard placed != nil || state?.isDead == true else {
                placedDeathsApplied.insert(key)
                continue
            }
            // A corpse that gets up follows its clip until the clip or its effect ends.
            guard
                !isRising(key), store.component(SavedCorpseRise.self, for: key) == nil,
                let pose = world.ragdollPose(of: key) else { continue }
            placedDeathsApplied.insert(key)
            if state == nil, placed?.startsDead == true {
                let dead = ActorDeathState(isDead: true)
                state = dead
                store.set(dead, for: key, in: pose.cell)
            }
            guard let state, state.isDead else { continue }
            layDown(resident, recordPose: state.restingTransform == nil ? placed?.pose : nil)
        }
        if !residents.isEmpty {
            isBehindSave = false
        }
    }
}
