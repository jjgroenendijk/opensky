// HUD acceptance against the user's read-only Skyrim SE install.
// The walk-route farm door supplies real interaction metadata and collision;
// numeric A/B evidence plus rendered frames stay in ignored .logs/.

import Foundation
import Metal
import MetalKit
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsSWF
@testable import OpenSkyGameData
@testable import OpenSkyMenus
@testable import OpenSkyNavigation
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyTagsTesting
@testable import OpenSkyWorldInterface
import simd
import Testing

@Suite(.tags(.acceptance, .gpu))
struct HUDAcceptanceRealDataTests {
    private static let width = 1280
    private static let height = 720

    @Test(.enabled(if: RealDataEnvironment.canRender))
    @MainActor
    func walkModeDoorPromptChangesRenderedPixels() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let device = try #require(RealDataEnvironment.device)
        let fileSystem = VirtualFileSystem(root: root)
        let scene = try makeFarmScene(
            root: root,
            device: device,
            fileSystem: fileSystem
        )
        let target = try makeWalkTarget(scene: scene)
        let prompt = try #require(HUDCore.prompt(for: target))
        #expect(target.interaction.reference == WalkPathRoute.farmDoor)
        #expect(target.interaction.action == .open)

        let renderer = try makeRenderer(device: device)
        let movie = try SWFMovieLoader(fileSystem: fileSystem).load(
            path: HUDMovieBridge.moviePath
        )
        try renderer.setSWFMovie(movie)
        let runtime = try #require(try renderer.startSWFRuntime())
        try HUDMovieBridge.validate(runtime: runtime)
        HUDMovieBridge.initialize(runtime: runtime, activationPrompt: nil)
        try assertAuthoredPlaceholderTextIsHidden(runtime)
        let hidden = try render(renderer)

        try renderer.updateSWFRuntime { runtime in
            HUDMovieBridge.setActivationPrompt(prompt, runtime: runtime)
        }
        let visible = try render(renderer)
        let changed = RenderedPixels.changedCount(hidden.pixels, visible.pixels, tolerance: 8)
        #expect(changed > 100, "live door prompt changed only \(changed) pixels")
        #expect(renderer.lastSWFDrawStats.skippedItems == 0)

        try FileManager.default.createDirectory(
            at: Self.logs,
            withIntermediateDirectories: true
        )
        try FrameScreenshot.write(
            texture: hidden.texture,
            to: Self.logs.appending(path: "hud-door-prompt-off.png")
        )
        try FrameScreenshot.write(
            texture: visible.texture,
            to: Self.logs.appending(path: "hud-door-prompt-on.png")
        )
        let report = """
        [INFO] walk-mode target: \(target.interaction.reference) \
        \(target.interaction.actionLabel) \(target.interaction.name)
        [INFO] target distance: \(target.distance)
        [INFO] live prompt: \(prompt)
        [INFO] prompt off/on changed pixels: \(changed)
        """
        try report.write(
            to: Self.logs.appending(path: "hud-acceptance.log"),
            atomically: true,
            encoding: .utf8
        )
        print(report)
    }

    private func assertAuthoredPlaceholderTextIsHidden(
        _ runtime: SWFMovieRuntime
    ) throws {
        for path in [
            "/HUDMovieBaseInstance/RolloverInfoInstance",
            "/HUDMovieBaseInstance/GrayBarInstance",
            "/HUDMovieBaseInstance/SubtitleTextHolder"
        ] {
            let node = try #require(runtime.node(atPath: path, from: runtime.root))
            #expect(!node.isVisible)
        }
    }

    private func makeFarmScene(
        root: GameDataRoot,
        device: any MTLDevice,
        fileSystem: VirtualFileSystem
    ) throws -> CellScene {
        let file = try ESMFile(url: root.dataURL.appending(path: "Skyrim.esm"))
        let textures = try TextureLibrary(fileSystem: fileSystem, device: device)
        let meshes = MeshLibrary(
            fileSystem: fileSystem,
            device: device,
            textures: textures
        )
        return try CellSceneBuilder(
            file: file,
            meshes: meshes,
            textures: textures,
            fileSystem: fileSystem
        ).buildScene(
            worldspaceEditorID: FirstRenderCell.worldspaceEditorID,
            gridX: WalkPathRoute.farmCell.x,
            gridY: WalkPathRoute.farmCell.y
        )
    }

    private func makeWalkTarget(scene: CellScene) throws -> InteractionTarget {
        let interaction = try #require(scene.interactions[WalkPathRoute.farmDoor])
        // A door's collision moves with its leaf, so the scene keeps it apart from
        // the static shapes.
        let shapes = scene.staticCollision.shapes.filter {
            $0.reference == WalkPathRoute.farmDoor
        } + scene.doorCollision.filter { $0.reference == WalkPathRoute.farmDoor }
            .flatMap { $0.fixed + $0.leaves.joined() }
        #expect(!shapes.isEmpty, "walk-route farm door has no collision")
        let hit = try #require(Self.raycastDoor(shapes))
        return InteractionTarget(
            interaction: interaction,
            hitPosition: hit.position,
            distance: hit.distance
        )
    }

    private static func raycastDoor(
        _ shapes: [StaticCollisionShape]
    ) -> InteractionRayHit? {
        for shape in shapes {
            let center = (shape.bounds.min + shape.bounds.max) / 2
            let extents = (shape.bounds.max - shape.bounds.min) / 2
            for axis in 0 ..< 3 {
                var offset = SIMD3<Float>(repeating: 0)
                offset[axis] = extents[axis] + 32
                for sign: Float in [-1, 1] {
                    let origin = center + offset * sign
                    guard
                        let ray = InteractionRay(origin: origin, direction: center - origin),
                        let hit = InteractionRaycaster.nearestHit(ray: ray, shapes: shapes)
                    else { continue }
                    return hit
                }
            }
        }
        return nil
    }

    private static var logs: URL {
        get throws { try RepositoryLogs.directory() }
    }

    @MainActor
    private func makeRenderer(device: any MTLDevice) throws -> Renderer {
        try RenderedPixels.offscreenRenderer(device: device, width: Self.width, height: Self.height)
    }

    @MainActor
    private func render(_ renderer: Renderer) throws -> (texture: any MTLTexture, pixels: [UInt8]) {
        try RenderedPixels.renderFrame(renderer, width: Self.width, height: Self.height)
    }
}
