// Actors their record places dead, and the `XRGD` pose they lie in
// (docs/skyrim/formats/placed-references.md#how-the-game-uses-the-reference-extras).

import OpenSkyActorsInterface
import OpenSkyWorldState

extension RagdollCoordinator {
    /// An actor placed dead loads dead without death events. A dead one with a record
    /// pose and no resting place of its own ragdolls from that pose; a mismatched pose
    /// makes it ragdoll from its skeleton pose.
    func applyPlacedDeaths(runtime: RagdollRuntime) {
        let residents = world.ragdollResidents.map(\.key)
        placedDeathsApplied.formIntersection(residents)
        for key in residents where !placedDeathsApplied.contains(key) {
            guard let placed = world.placedDeath(of: key) else {
                placedDeathsApplied.insert(key)
                continue
            }
            guard let pose = world.ragdollPose(of: key) else { continue }
            placedDeathsApplied.insert(key)
            var state = store.component(ActorDeathState.self, for: key)
            if state == nil, placed.startsDead {
                state = ActorDeathState(isDead: true)
                store.set(ActorDeathState(isDead: true), for: key, in: pose.cell)
            }
            guard
                let state, state.isDead, state.restingTransform == nil,
                let stored = placed.pose
            else { continue }
            storedPoses[key] = stored
            runtime.activate(key, instant: true)
            storedPoses[key] = nil
        }
    }
}
