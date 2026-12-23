// The world map's LOD: the whole map world at one locked terrain level and one locked object
// level, with no loaded cells cut out (docs/skyrim/ui/world-map.md#world-map).

import OpenSkyFormatsCore
public import OpenSkyFormatsMesh
import OpenSkyRendering
import OpenSkyRenderResources

/// `uLockedTerrainLOD` and `uLockedObjectMapLOD`.
nonisolated public struct LockedLODLevels: Equatable, Sendable {
    public var terrain: Int32
    public var objects: Int32

    public static let vanilla = Self(terrain: 32, objects: 16)

    public init(terrain: Int32, objects: Int32) {
        self.terrain = terrain
        self.objects = objects
    }
}

nonisolated extension DistantLODSelection {
    /// Every whole block of the world's LOD area: terrain at `levels.terrain`, objects at
    /// `levels.objects`. A level the world does not have becomes its nearest level.
    public static func lockedBlocks(
        worldspace: String,
        settings: LODSettings,
        levels: LockedLODLevels = .vanilla
    ) -> [DistantLODBlock] {
        let name = worldspace.lowercased()
        let terrain = nearestLevel(levels.terrain, in: settings)
        let objects = nearestLevel(levels.objects, in: settings)
        return lockedOrigins(settings: settings, level: terrain).map {
            makeLockedBlock(kind: .terrain, worldspace: name, level: terrain, origin: $0)
        } + lockedOrigins(settings: settings, level: objects).map {
            makeLockedBlock(kind: .objects, worldspace: name, level: objects, origin: $0)
        }
    }

    static func nearestLevel(_ level: Int32, in settings: LODSettings) -> Int32 {
        let levels = settings.levels
        return levels.min { abs($0 - level) < abs($1 - level) } ?? level
    }

    /// The block origins that tile the area from its south-west corner.
    static func lockedOrigins(settings: LODSettings, level: Int32) -> [CellCoordinate] {
        guard level > 0 else { return [] }
        var origins: [CellCoordinate] = []
        var x = Int64(settings.origin.x)
        let limitX = x + Int64(settings.stride)
        while x + Int64(level) <= limitX {
            var y = Int64(settings.origin.y)
            let limitY = y + Int64(settings.stride)
            while y + Int64(level) <= limitY {
                origins.append(CellCoordinate(x: Int32(x), y: Int32(y)))
                y += Int64(level)
            }
            x += Int64(level)
        }
        return origins
    }

    private static func makeLockedBlock(
        kind: DistantLODBlock.Kind, worldspace: String, level: Int32, origin: CellCoordinate
    ) -> DistantLODBlock {
        let folder = kind == .objects ? "objects\\" : ""
        let ext = kind == .objects ? "bto" : "btr"
        return DistantLODBlock(
            kind: kind, level: level, origin: origin,
            path: "meshes\\terrain\\\(worldspace)\\\(folder)"
                + "\(worldspace).\(level).\(origin.x).\(origin.y).\(ext)",
            clipMask: nil
        )
    }
}

nonisolated extension DistantLODBuilder {
    /// The world map's LOD of `worldspace`: no trees, no large references, no loaded cells
    /// cut out. A block file that is missing is counted and skipped.
    public func buildLocked(
        worldspace: String,
        levels: LockedLODLevels = .vanilla,
        terrain: (any TerrainLODGenerating)? = nil
    ) throws -> DistantLODScene {
        _ = meshes.drainTouchedKeys()
        _ = textures.drainTouchedKeys()
        let settings = try settings(worldspace: worldspace)
        let selected = DistantLODSelection.lockedBlocks(
            worldspace: worldspace, settings: settings, levels: levels
        )
        var placements: [RenderPlacement] = []
        var land: [RenderPlacement] = []
        var missing = 0
        var generated = 0
        if let terrain {
            prepareGeneratedTerrain(selected[...], terrain: terrain)
        }
        for block in selected {
            do {
                if
                    block.kind == .terrain, let terrain,
                    let made = try generatedPlacement(for: block, terrain: terrain)
                {
                    land.append(made)
                    generated += 1
                } else {
                    let placed = try placement(for: block, hiding: nil)
                    if block.kind == .terrain {
                        land.append(placed)
                    } else {
                        placements.append(placed)
                    }
                }
            } catch {
                // A world's LOD area is square, so blocks past its land have no file.
                missing += 1
            }
        }
        var scene = DistantLODScene(
            renderScene: RenderScene(instances: land + placements),
            assets: CellAssets(
                meshKeys: meshes.drainTouchedKeys(), textureKeys: textures.drainTouchedKeys()
            ),
            blockCount: selected.count - missing,
            missingBlockCount: missing
        )
        scene.generatedTerrainBlockCount = generated
        scene.land = land.map { LODLandBlock($0) }
        return scene
    }
}
