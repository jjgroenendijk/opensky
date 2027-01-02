// Keeps the parts of moved objects with several bodies while their cell is not loaded, and in
// a save (docs/skyrim/physics/objects-with-several-bodies.md#what-a-save-keeps).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldState

extension CellStreamer {
    public func beginBodyArrival() {
        dynamicBodies.beginArrival()
    }

    /// Runs just before the snapshot of a save.
    public func storeObjectBodies() {
        storeObjectBodies { _ in true }
    }

    private func storeObjectBodies(where isKept: (CellSceneLocation) -> Bool) {
        for key in dynamicBodies.movedObjects.sorted() {
            guard
                let first = dynamicBodies.body(for: key), isKept(first.occupiedCell),
                let saved = dynamicBodies.savedBodies(of: key)
            else { continue }
            events.onObjectBodiesKept?(key, SavedObjectBodies(bodies: saved), first.placingCell)
        }
    }

    /// Retires the bodies outside `resident`, and keeps the parts of those that moved.
    func retainDynamicBodies(in resident: Set<CellSceneLocation>) {
        storeObjectBodies { !resident.contains($0) }
        dynamicBodies.retainBodies(occupying: resident)
    }

    /// Places the bodies of a new or rebuilt cell. An object that loads gets its kept parts.
    func placeDynamicBodies(
        _ placements: [DynamicBodyPlacement], in cell: CellSceneLocation, sequence: UInt64
    ) {
        let known = Set(dynamicBodies.bodies.map(\.key))
        dynamicBodies.setCell(cell, placements: placements, sequence: sequence)
        for placement in placements where placement.part?.index == 0 {
            guard
                !known.contains(placement.key),
                let saved = events.takeObjectBodies?(placement.key)
            else { continue }
            dynamicBodies.restore(saved.bodies, of: placement.key)
        }
    }
}
