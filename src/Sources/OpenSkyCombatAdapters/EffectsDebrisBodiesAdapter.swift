// Debris pieces among the loose bodies of the loaded cells.

import OpenSkyCombat
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkySessionInterface
import simd

struct EffectsDebrisBodiesAdapter: DebrisBodies {
    /// Weak: the explosions that hold this belong to the session.
    weak var game: (any EffectsWorldHost)?

    func addDebris(
        _ definition: DynamicBodyDefinition,
        at pose: (position: SIMD3<Float>, orientation: simd_quatf)
    ) -> ReferenceKey? {
        guard let streamer = game?.streamer else { return nil }
        let location = streamer.isInterior
            ? streamer.currentCellLocation
            : .exterior(CellCoordinate(containing: pose.position))
        guard let location else { return nil }
        return streamer.dynamicBodies.addDebris(definition, at: pose, in: location)
    }

    func debrisBody(_ key: ReferenceKey) -> DynamicBody? {
        game?.streamer.dynamicBodies.body(for: key)
    }

    func removeDebris(_ key: ReferenceKey) {
        game?.streamer.dynamicBodies.remove(key)
    }
}
