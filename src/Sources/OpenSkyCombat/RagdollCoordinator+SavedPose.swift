// Keeps the pose of each corpse while its model is not loaded, and in a save
// (docs/skyrim/physics/ragdoll.md#the-saved-pose).

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldState

extension RagdollCoordinator {
    /// Runs just before the snapshot of a save.
    public func storeRagdolls() {
        storeRagdolls { _ in true }
    }

    /// Keeps the corpses whose cell leaves memory.
    func storeDepartingRagdolls() {
        let resident = world.residentRagdollCells
        storeRagdolls { !resident.contains($0) }
    }

    private func storeRagdolls(where isKept: (CellSceneLocation) -> Bool) {
        guard let runtime else { return }
        for (key, instance) in runtime.world.ragdolls where key != .player && runtime.isDead(key) {
            guard let cell = runtime.world.cell(of: key), isKept(cell) else { continue }
            store.set(SavedRagdoll(instance), for: key, in: cell)
        }
    }

    /// Makes a loaded corpse a ragdoll: in the pose it was kept in, in the pose of its record,
    /// or else in the pose its model starts with.
    func layDown(_ resident: RagdollResident, recordPose: RagdollStoredPose?) {
        let key = resident.key
        guard let runtime, !runtime.pendingHandOffs.contains(key), !world.hasAshPile(key)
        else { return }
        let saved = store.component(SavedRagdoll.self, for: key)
        storedPoses[key] = saved == nil ? recordPose : nil
        defer { storedPoses[key] = nil }
        guard runtime.activate(key, instant: true), let saved else { return }
        runtime.restore(
            saved, of: key, near: resident.position, atRest: isBehindSave && saved.isStill
        )
        store.reset(.savedRagdoll, for: key)
    }
}
