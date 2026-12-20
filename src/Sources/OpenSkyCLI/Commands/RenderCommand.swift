// `render`: build one exterior cell scene from the install and render it
// offscreen to a PNG — the app's launch path (docs/skyrim/world/cell-scene.md)
// minus the window, using Renderer.renderOffscreen for a deterministic
// frame. Output goes wherever --out points; engine output (our pixels), not
// extracted game data.

import Foundation
import Metal
import MetalKit
import OpenSkyCells
import OpenSkyCLIArguments
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyMenus
import OpenSkyNavigation
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyTerrain
import OpenSkyWorld
import simd

/// The cells `render` built, their bounds, and the merged scene with distant LOD.
struct RenderSceneBuild {
    let cellScenes: [CellScene]
    let bounds: (min: SIMD3<Float>, max: SIMD3<Float>)
    let scene: RenderScene
}

enum RenderCommand {
    /// Production streaming footprint: target plus two rings (5x5).
    private static let neighborOffsets: [(dx: Int32, dy: Int32)] = (-2 ... 2).flatMap { y in
        (-2 ... 2).map { x in (Int32(x), Int32(y)) }
    }

    static func run(context: CLIContext, arguments: RenderArguments) throws {
        let options = try parseOptions(arguments)

        guard
            let device = MTLCreateSystemDefaultDevice(),
            device.supportsFamily(.metal4)
        else {
            throw CLIError.failure("no Metal 4 GPU available")
        }

        // One shared builder so the 5x5 + LOD dedup cache residency.
        let builder = try makeBuilder(
            context: context, device: device, settings: options.effects.settings
        )
        let built = try buildRenderScene(builder: builder, options: options)
        let (cellScenes, scene) = (built.cellScenes, built.scene)
        let detection = options.detectionOverlay
            ? RenderDetection.warmedDetection(cellScenes, context: context)
            : nil
        let framesActor = options.effects.membrane != nil || arguments.effects.frameActor
        let membrane = framesActor ? MembraneSubject(scene: scene) : nil
        let camera = membrane?.camera ?? SceneCamera.framing(bounds: built.bounds)
        let render = try OffscreenRender.renderOffscreen(
            device: device,
            scene: scene,
            camera: zoomed(camera, zoom: options.zoom),
            size: options.size,
            timeOfDay: options.timeOfDay,
            uiScene: options.uiSample ? .overlaySample : .empty,
            navigationOverlayGraph: options.navmeshOverlay
                ? makeNavigationGraph(cellScenes) : nil,
            detectionOverlay: detection?.runtime,
            frames: options.effects.faceSun ? max(options.effects.frames, 2)
                : options.effects.frames,
            afterFirstFrame: { gameSession in
                if options.effects.faceSun {
                    RenderEffects.faceSun(gameSession, from: camera)
                }
            },
            configure: { gameSession in
                try RenderEffects.applyEffects(
                    options.effects,
                    to: gameSession,
                    scene: EffectCaptureScene(
                        context: context, builder: builder,
                        worldspace: options.worldspace, membraneOwner: membrane?.owner
                    )
                )
            },
            inspect: RenderEffectsReadout.printEffectState
        )
        if let detection {
            RenderDetection.printDetectionStats(detection.runtime)
        }
        try RenderReporting.report(
            render,
            scene: scene,
            output: options.output,
            overlays: (
                ui: options.uiSample,
                world: options.navmeshOverlay || options.detectionOverlay
            )
        )
    }

    private static func buildRenderScene(
        builder: CellSceneBuilder, options: Options
    ) throws -> RenderSceneBuild {
        let cellScenes = buildCellScenes(
            builder: builder,
            worldspace: options.worldspace,
            grid: (options.gridX, options.gridY),
            neighbors: options.neighbors
        )
        guard !cellScenes.isEmpty else {
            throw CLIError.failure("no cells built")
        }
        guard let bounds = unionBounds(cellScenes) else {
            throw CLIError.failure("nothing drew — no bounds to frame a camera on")
        }
        let scene = try sceneWithLOD(
            builder: builder,
            cellScenes: cellScenes,
            worldspace: options.worldspace,
            center: CellCoordinate(x: options.gridX, y: options.gridY)
        )
        return RenderSceneBuild(cellScenes: cellScenes, bounds: bounds, scene: scene)
    }

    private static func buildCellScenes(
        builder: CellSceneBuilder,
        worldspace: String,
        grid: (gridX: Int32, gridY: Int32),
        neighbors: Bool
    ) -> [CellScene] {
        let (gridX, gridY) = (grid.gridX, grid.gridY)
        let offsets = neighbors ? neighborOffsets : [(dx: 0, dy: 0)]
        return offsets.compactMap { offset in
            let x = gridX + offset.dx
            let y = gridY + offset.dy
            do {
                let scene = try builder.buildScene(
                    worldspaceEditorID: worldspace,
                    gridX: x,
                    gridY: y
                )
                print(scene.summary.summaryLine)
                return scene
            } catch {
                printError("[WARN] cell (\(x),\(y)) skipped: \(String(describing: error))")
                return nil
            }
        }
    }

    private static func makeNavigationGraph(_ scenes: [CellScene]) -> RuntimeNavigationGraph {
        var graph = RuntimeNavigationGraph()
        for scene in scenes {
            guard let location = scene.location else { continue }
            graph.setCell(location, scene: scene)
        }
        return graph
    }

    private static func sceneWithLOD(
        builder: CellSceneBuilder,
        cellScenes: [CellScene],
        worldspace: String,
        center: CellCoordinate
    ) throws -> RenderScene {
        // Hide only the cells actually built: hiding the whole 5x5 while
        // rendering a single cell (no --neighbors) left a 24-cell ring with
        // neither full terrain nor LOD — sky showed through the gap.
        let built = Set(cellScenes.compactMap { scene -> CellCoordinate? in
            if case let .exterior(coordinate) = scene.location {
                return coordinate
            }
            return nil
        })
        let lod = try builder.terrainBuilder.distantLOD.buildDistantLOD(
            worldspaceEditorID: worldspace,
            center: center,
            hiddenCells: built
        )
        if let lod {
            let brightnessGain = unsafe String(
                format: "%.3f",
                lod.renderScene.terrainLODBrightness?.gain ?? .nan
            )
            print(
                "[INFO] distant LOD: \(lod.blockCount) blocks, "
                    + "\(lod.missingBlockCount) unavailable, \(lod.treeBlockCount) tree blocks, "
                    + "\(lod.missingTreeBlockCount) unavailable tree blocks, "
                    + "\(lod.treeInstanceCount) trees, "
                    + "\(lod.largeReferenceCount) large references, "
                    + "\(lod.generatedTerrainBlockCount) generated terrain blocks, terrain gain "
                    + brightnessGain
            )
        }
        var scenes = cellScenes.map(\.renderScene)
        if let lod {
            scenes.append(lod.renderScene)
        }
        return RenderScene(merging: scenes)
    }

    /// Enclosing AABB over every built cell's bounds; nil input/all-nil
    /// bounds -> nil (nothing drew anywhere).
    private static func unionBounds(
        _ cellScenes: [CellScene]
    ) -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
        var result: (min: SIMD3<Float>, max: SIMD3<Float>)?
        for bounds in cellScenes.compactMap(\.bounds) {
            guard let existing = result else {
                result = bounds
                continue
            }
            result = (
                min: simd_min(existing.min, bounds.min),
                max: simd_max(existing.max, bounds.max)
            )
        }
        return result
    }

    /// One VFS + ESM + MeshLibrary/TextureLibrary/CellSceneBuilder trio.
    /// Reusing one instance across multiple `buildScene` calls (the
    /// `--neighbors` grid) shares the STAT index and dedups mesh/texture
    /// residency across cells — `--neighbors` calls this once, `buildScene`
    /// calls it once per invocation.
    /// `settings` go over the saved player settings, so the view distances follow them.
    static func makeBuilder(
        context: CLIContext,
        device: any MTLDevice,
        settings: [PlayerSettingID: Double] = [:]
    ) throws -> CellSceneBuilder {
        try ColdCellBuilder.makeBuilder(
            data: (context.loadOrder(), context.makeFileSystem()),
            device: device, recorder: nil,
            terrainLOD: ColdCellBuilder.terrainLODStore(
                root: context.root,
                settings: RenderSettingsFile.savedSettings(overriddenBy: settings)
            )
        )
    }
}
