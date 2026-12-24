// One built distant ring: what it draws, and the counts and cells the streamer reads back.

public import OpenSkyFormatsCore
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources

nonisolated public struct DistantLODScene: Sendable {
    public let renderScene: RenderScene
    public let assets: CellAssets
    public let blockCount: Int
    public let missingBlockCount: Int
    public let treeBlockCount: Int
    public let missingTreeBlockCount: Int
    public let treeInstanceCount: Int
    /// Cells past the loaded grid whose large references draw their full model.
    public let largeReferenceCells: Set<CellCoordinate>
    /// Built without the large-reference ring, which a later build adds.
    public let largeReferencesPending: Bool
    /// Large references drawn with their full model.
    public let largeReferenceCount: Int
    /// Cell segments of object LOD large-reference shapes the ring hid.
    public let hiddenLargeReferenceSegments: Int
    /// Is Full LOD references drawn past the loaded grid.
    public private(set) var fullLODReferenceCount = 0
    /// Terrain blocks drawn from the generated LOD instead of the vanilla files.
    public internal(set) var generatedTerrainBlockCount = 0
    /// The terrain blocks of the world map's LOD, for the land height under its camera.
    var land: [LODLandBlock] = []
    /// The cells whose distant water the visibility data hides.
    public internal(set) var unseenWaterCells: Set<CellCoordinate> = []
    /// Object IDs whose enable change must rebuild the ring.
    public private(set) var watchedObjectIDs: Set<UInt32> = []

    public init(
        renderScene: RenderScene,
        assets: CellAssets,
        blockCount: Int,
        missingBlockCount: Int,
        treeBlockCount: Int = 0,
        missingTreeBlockCount: Int = 0,
        treeInstanceCount: Int = 0,
        largeReferenceCells: Set<CellCoordinate> = [],
        largeReferencesPending: Bool = false,
        largeReferenceCount: Int = 0,
        hiddenLargeReferenceSegments: Int = 0
    ) {
        self.renderScene = renderScene
        self.assets = assets
        self.blockCount = blockCount
        self.missingBlockCount = missingBlockCount
        self.treeBlockCount = treeBlockCount
        self.missingTreeBlockCount = missingTreeBlockCount
        self.treeInstanceCount = treeInstanceCount
        self.largeReferenceCells = largeReferenceCells
        self.largeReferencesPending = largeReferencesPending
        self.largeReferenceCount = largeReferenceCount
        self.hiddenLargeReferenceSegments = hiddenLargeReferenceSegments
    }

    /// The highest land under `point`; nil where no block has land.
    public func landHeight(at point: SIMD2<Float>) -> Float? {
        land.lazy.compactMap { $0.height(at: point) }.max()
    }

    /// The same ring, drawn with the worldspace's fitted terrain LOD curve.
    public func with(terrainLODBrightness: TerrainLODBrightness) -> DistantLODScene {
        var scene = renderScene
        scene.terrainLODBrightness = terrainLODBrightness
        return replacing(renderScene: scene)
    }

    /// The same ring with distant water planes added.
    public func adding(water: [WaterDrawItem]) -> DistantLODScene {
        replacing(renderScene: RenderScene(merging: [
            renderScene, RenderScene(instances: [], water: water)
        ]))
    }

    /// The same ring with the full models of its large references, and their assets.
    public func adding(largeReferences: [RenderPlacement], assets added: CellAssets)
        -> DistantLODScene
    {
        guard !largeReferences.isEmpty else { return self }
        return replacing(
            renderScene: RenderScene(merging: [
                renderScene, RenderScene(instances: largeReferences)
            ]),
            assets: CellAssets(
                meshKeys: assets.meshKeys.union(added.meshKeys),
                textureKeys: assets.textureKeys.union(added.textureKeys)
            ),
            largeReferenceCount: largeReferenceCount + largeReferences.count
        )
    }

    /// The same ring with the Is Full LOD references past the loaded grid, and their assets.
    public func adding(fullLODReferences: [RenderPlacement], assets added: CellAssets)
        -> DistantLODScene
    {
        guard !fullLODReferences.isEmpty else { return self }
        var scene = replacing(
            renderScene: RenderScene(merging: [
                renderScene, RenderScene(instances: fullLODReferences)
            ]),
            assets: CellAssets(
                meshKeys: assets.meshKeys.union(added.meshKeys),
                textureKeys: assets.textureKeys.union(added.textureKeys)
            )
        )
        scene.fullLODReferenceCount = fullLODReferenceCount + fullLODReferences.count
        return scene
    }

    private func replacing(
        renderScene: RenderScene,
        assets: CellAssets? = nil,
        largeReferenceCount: Int? = nil
    ) -> DistantLODScene {
        var scene = DistantLODScene(
            renderScene: renderScene,
            assets: assets ?? self.assets,
            blockCount: blockCount,
            missingBlockCount: missingBlockCount,
            treeBlockCount: treeBlockCount,
            missingTreeBlockCount: missingTreeBlockCount,
            treeInstanceCount: treeInstanceCount,
            largeReferenceCells: largeReferenceCells,
            largeReferencesPending: largeReferencesPending,
            largeReferenceCount: largeReferenceCount ?? self.largeReferenceCount,
            hiddenLargeReferenceSegments: hiddenLargeReferenceSegments
        )
        scene.fullLODReferenceCount = fullLODReferenceCount
        scene.generatedTerrainBlockCount = generatedTerrainBlockCount
        scene.watchedObjectIDs = watchedObjectIDs
        scene.land = land
        scene.unseenWaterCells = unseenWaterCells
        return scene
    }

    /// The same ring, rebuilt when one of `objectIDs` is enabled or disabled.
    public func watching(_ objectIDs: Set<UInt32>) -> DistantLODScene {
        var scene = self
        scene.watchedObjectIDs.formUnion(objectIDs)
        return scene
    }
}
