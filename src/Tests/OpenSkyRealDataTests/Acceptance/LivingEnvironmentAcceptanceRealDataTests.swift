// Integrated acceptance against user's read-only Skyrim SE install.
// One exterior combines actors, shadows, forced rain, world particles,
// precipitation, and grass; Chillfurrow Farm interior combines animation +
// its applicable fire effect. Numeric A/B deltas + PNGs stay in ignored .logs/.

import Foundation
import Metal
import MetalKit
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyTagsTesting
@testable import OpenSkyWeather
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import Testing

@Suite(.tags(.acceptance, .gpu))
struct LivingEnvironmentAcceptanceRealDataTests {
    private static let size = (width: 640, height: 360)

    private struct Frame {
        let texture: any MTLTexture
        let pixels: [UInt8]
    }

    private static let fireSides: [SIMD3<Float>] = [
        SIMD3(1, 0, 0.5), SIMD3(-1, 0, 0.5), SIMD3(0, 1, 0.5), SIMD3(0, -1, 0.5)
    ]

    private static func camera(at fire: SIMD3<Float>, from side: SIMD3<Float>) -> SceneCamera {
        SceneCamera.framing(bounds: (min: fire, max: fire), from: side, distance: 120)
    }

    private struct ExteriorDeltas {
        let animation: Int
        let shadow: Int
        let weather: Int
        let particles: Int
        let precipitation: Int
        let grass: Int
        let combined: Int
        let allOff: Frame
    }

    @Test(.enabled(if: RealDataEnvironment.canRender))
    @MainActor
    func exteriorAndInteriorRunEveryApplicableSystem() throws {
        let harness = try makeHarness()
        let exterior = try harness.builder.buildScene(
            worldspaceEditorID: FirstRenderCell.worldspaceEditorID,
            gridX: WalkPathRoute.farmCell.x,
            gridY: WalkPathRoute.farmCell.y
        )
        let exteriorEvidence = try verifyExterior(exterior, weather: harness.weather)

        let interior = try harness.builder.interiorBuilder.buildInteriorScene(
            cellFormID: WalkPathRoute.farmInterior
        )
        let interiorEvidence = try verifyInterior(interior)
        let report = exteriorEvidence + "\n" + interiorEvidence
        try report.write(
            to: Self.logs.appending(path: "living-environment-acceptance.log"),
            atomically: true,
            encoding: .utf8
        )
        print(report)
    }

    @MainActor
    private func verifyExterior(_ scene: CellScene, weather: WeatherSystem) throws -> String {
        #expect(scene.summary.actorAnimatedCount > 0)
        #expect(!scene.renderScene.animations.isEmpty)
        #expect(!scene.renderScene.particles.isEmpty)
        #expect(!scene.renderScene.grass.isEmpty)
        #expect(scene.renderScene.sky != nil)
        let rain = try #require(weather.store.weather(for: .rain))
        weather.forceWeather(rain.formID, transition: .instant)
        let gameSession = try makeSession(scene: scene)
        let renderer = gameSession.renderer
        gameSession.weather = weather
        gameSession.timeOfDay = 13
        gameSession.weatherSteps.updateWeather(deltaTime: 0)
        renderer.adoptFrameInput(gameSession.frameInput)
        renderer.seekParticles(to: 1.25)
        for _ in 0 ..< 45 {
            renderer.updatePrecipitation(deltaTime: 1 / 30)
        }
        let allOn = try frame(renderer, time: 1.25)
        let precipitation = renderer.precipitation.snapshot
        let shadow = renderer.lastShadowDrawStats
        let grass = renderer.lastGrassDrawStats
        #expect(renderer.lastAnimationUpdatedBoneCount > 0)
        // The farm's one particle system is the windmill's splinter burst, which its
        // emitter controller keeps off. Live emission is checked in the interior.
        #expect(precipitation.rainLiveCount > 0)
        #expect(shadow.drawnInstances > 0)
        #expect(grass.drawnInstances > 0)

        let deltas = try exteriorDeltas(gameSession, baseline: allOn.pixels)
        #expect(deltas.combined > 250)
        try Self.write(allOn.texture, name: "living-exterior-all-on.png")
        try Self.write(deltas.allOff.texture, name: "living-exterior-all-off.png")
        return """
        [INFO] living exterior (7,-3): \(scene.summary.actorAnimatedCount) animated actors, \
        \(scene.renderScene.particles.count) particle systems, \
        \(scene.grassPlacements.count) grass placements
        [INFO] live exterior: \(renderer.lastAnimationUpdatedBoneCount) bind-pose bones after \
        A/B, \(precipitation.rainLiveCount) rain, \(shadow.drawnInstances) shadow casters, \
        \(grass.drawnInstances) grass instances
        [INFO] A/B changed pixels: animation=\(deltas.animation), shadows=\(deltas.shadow), \
        weather=\(deltas.weather), particles=\(deltas.particles), \
        precipitation=\(deltas.precipitation), grass=\(deltas.grass), \
        all-on/all-off=\(deltas.combined)
        """
    }

    @MainActor
    private func exteriorDeltas(
        _ gameSession: GameSession,
        baseline: [UInt8]
    ) throws -> ExteriorDeltas {
        let renderer = gameSession.renderer
        let animation = try toggledDelta(renderer, against: (baseline, 1.25)) {
            renderer.actorAnimationsEnabled = false
        } restore: { renderer.actorAnimationsEnabled = true }
        let shadow = try toggledDelta(renderer, against: (baseline, 1.25)) {
            renderer.shadowQuality = .off
        } restore: { renderer.shadowQuality = .high }
        let weather = try toggledDelta(renderer, against: (baseline, 1.25)) {
            gameSession.sky.weatherEnabled = false
        } restore: { gameSession.sky.weatherEnabled = true }
        let particles = try toggledDelta(renderer, against: (baseline, 1.25)) {
            renderer.particlesEnabled = false
        } restore: { renderer.particlesEnabled = true }
        let precipitation = try toggledDelta(renderer, against: (baseline, 1.25)) {
            renderer.precipitationEnabled = false
        } restore: { renderer.precipitationEnabled = true }
        let grass = try toggledDelta(renderer, against: (baseline, 1.25)) {
            renderer.grassEnabled = false
        } restore: { renderer.grassEnabled = true }
        renderer.actorAnimationsEnabled = false
        renderer.shadowQuality = .off
        gameSession.sky.weatherEnabled = false
        renderer.particlesEnabled = false
        renderer.precipitationEnabled = false
        renderer.grassEnabled = false
        let allOff = try frame(renderer, time: 1.25)
        return ExteriorDeltas(
            animation: animation,
            shadow: shadow,
            weather: weather,
            particles: particles,
            precipitation: precipitation,
            grass: grass,
            combined: RenderedPixels.changedCount(baseline, allOff.pixels, tolerance: 8),
            allOff: allOff
        )
    }

    @MainActor
    private func verifyInterior(_ scene: CellScene) throws -> String {
        #expect(scene.summary.actorAnimatedCount > 0)
        #expect(!scene.renderScene.animations.isEmpty)
        #expect(!scene.renderScene.particles.isEmpty)
        // The house is closed, so the camera stands inside and looks at a fire. A wall may
        // block one side of it, so the side that shows the most motion counts.
        let fire = try #require(scene.renderScene.particles.first)
            .simulator.placementTransform.columns.3
        let views = try Self.fireSides.map { side in
            let renderer = try makeSession(
                scene: scene, camera: Self.camera(at: SIMD3(fire.x, fire.y, fire.z), from: side)
            ).renderer
            let (first, second) = try (frame(renderer, time: 0.5), frame(renderer, time: 1.0))
            let changed = RenderedPixels.changedCount(first.pixels, second.pixels, tolerance: 8)
            return (renderer: renderer, first: first, second: second, changed: changed)
        }
        let (renderer, first, second, changed) = try #require(
            views.max { $0.changed < $1.changed }
        )
        let live = scene.renderScene.particles.reduce(0) { $0 + $1.liveCount }
        #expect(renderer.lastAnimationUpdatedBoneCount > 0)
        #expect(live > 0)
        #expect(renderer.precipitation.snapshot.state == .none)
        #expect(changed > 0)
        try Self.write(first.texture, name: "living-interior-a.png")
        try Self.write(second.texture, name: "living-interior-b.png")
        return "[INFO] living interior 00016204: \(scene.summary.actorAnimatedCount) animated "
            + "actor, \(scene.renderScene.particles.count) particle system, \(live) live; "
            + "exact-time changed pixels=\(changed); no precipitation"
    }

    @MainActor
    private func makeSession(
        scene: CellScene, camera: SceneCamera? = nil
    ) throws -> GameSession {
        let device = try #require(RealDataEnvironment.device)
        var bounds = try #require(scene.bounds)
        // A default-height water plane sits far below the land and would push the
        // camera past the grass draw distance, so the frame starts at the ground.
        if let ground = scene.terrainHeightField?.heights.min() {
            bounds.min.z = max(bounds.min.z, ground)
        }
        let view = MTKView(
            frame: CGRect(x: 0, y: 0, width: Self.size.width, height: Self.size.height),
            device: device
        )
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        return try GameSession(
            view: view,
            scene: scene.renderScene,
            camera: camera ?? SceneCamera.framing(bounds: bounds)
        )
    }

    @MainActor
    private func frame(_ renderer: Renderer, time: Float) throws -> Frame {
        let texture = try renderer.renderOffscreen(
            width: Self.size.width,
            height: Self.size.height,
            animationTime: time
        )
        return Frame(texture: texture, pixels: RenderedPixels.read(texture))
    }

    @MainActor
    private func toggledDelta(
        _ renderer: Renderer,
        against: (baseline: [UInt8], time: Float),
        toggle: () -> Void,
        restore: () -> Void
    ) throws -> Int {
        let (baseline, time) = (against.baseline, against.time)
        toggle()
        let pixels = try frame(renderer, time: time).pixels
        restore()
        return RenderedPixels.changedCount(baseline, pixels, tolerance: 8)
    }

    private func makeHarness() throws -> (builder: CellSceneBuilder, weather: WeatherSystem) {
        let root = try #require(RealDataEnvironment.dataRoot)
        let device = try #require(RealDataEnvironment.device)
        let fileSystem = VirtualFileSystem(root: root)
        let file = try ESMFile(url: root.dataURL.appending(path: "Skyrim.esm"))
        let textures = try TextureLibrary(fileSystem: fileSystem, device: device)
        let meshes = MeshLibrary(fileSystem: fileSystem, device: device, textures: textures)
        let builder = CellSceneBuilder(
            file: file,
            meshes: meshes,
            textures: textures,
            fileSystem: fileSystem
        )
        let weather = try #require(
            WeatherSystem(file: file, worldspaceEditorID: FirstRenderCell.worldspaceEditorID)
        )
        return (builder, weather)
    }

    private static var logs: URL {
        get throws { try RepositoryLogs.directory() }
    }

    private static func write(_ texture: any MTLTexture, name: String) throws {
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try FrameScreenshot.write(texture: texture, to: logs.appending(path: name))
    }
}
