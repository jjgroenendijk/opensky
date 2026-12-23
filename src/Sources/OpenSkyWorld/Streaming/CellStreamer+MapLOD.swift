// The world map draws the map world's LOD at its locked levels in place of the loaded
// cells, indoors as well, and the loaded world comes back unchanged when it closes
// (docs/skyrim/ui/world-map.md#world-map).

import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyTerrain

/// The world map's LOD: the world it was asked for, and its scene once built.
public struct WorldMapLOD {
    /// The map world, while the map draws.
    public internal(set) var worldspace: String?
    /// Nil until the build arrives, and after the map closes.
    public internal(set) var scene: DistantLODScene?
    /// Map LOD builds integrated since the session started, for `state menu`.
    public internal(set) var builtCount = 0

    public init() {}
}

extension CellStreamer {
    public var worldMapLODWorld: String? {
        mapLOD.worldspace
    }

    public var worldMapLODBlockCount: Int? {
        mapLOD.scene?.blockCount
    }

    public func worldMapLandHeight(at point: SIMD2<Float>) -> Float? {
        mapLOD.scene?.landHeight(at: point)
    }

    var mapLODSteps: MapLODSteps {
        MapLODSteps(owner: self)
    }

    /// Starts drawing the world map's LOD of `worldspace`, or, with nil, the loaded world
    /// again. The scene changes once the build arrives.
    public func showWorldMapLOD(_ worldspace: String?) {
        MapLODSteps(owner: self).show(worldspace)
    }

    struct MapLODSteps {
        let owner: CellStreamer

        func show(_ worldspace: String?) {
            guard worldspace?.lowercased() != owner.mapLOD.worldspace?.lowercased() else {
                return
            }
            let leaving = owner.mapLOD.scene
            owner.mapLOD.worldspace = worldspace
            owner.mapLOD.scene = nil
            if let worldspace {
                owner.runner.enqueueMapLOD(worldspaceEditorID: worldspace)
            }
            guard let leaving else { return }
            owner.builds.recomposeAndSink()
            owner.coverage.evictUnused(leaving.assets)
        }

        /// Takes a finished build for the map world now asked for; true when the scene
        /// changed. A build for a map that has closed is dropped.
        func integrate() -> Bool {
            var changed = false
            for entry in owner.runner.drainCompletedMapLOD() {
                let scene = attempt { try entry.result.get() }
                guard
                    let scene,
                    entry.worldspaceEditorID.lowercased() == owner.mapLOD.worldspace?.lowercased()
                else {
                    if let scene {
                        owner.coverage.evictUnused(scene.assets)
                    }
                    continue
                }
                let replaced = owner.mapLOD.scene
                owner.mapLOD.scene = scene
                owner.mapLOD.builtCount += 1
                changed = true
                if let replaced {
                    owner.coverage.evictUnused(replaced.assets)
                }
            }
            return changed
        }
    }
}
