// `Renderer.setScene` through real offscreen frames. A larger scene regrows
// the draw-uniform ring while old frames may still be in flight, an empty
// scene renders pure clear, and so does an empty cover over fog. Skips without Metal 4.

import Foundation
import Metal
import MetalKit
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct RendererSceneSwapTests {
    private static let device = OffscreenRendererFixture.device
    private static let hasMetal4Device = OffscreenRendererFixture.hasMetal4Device

    private static let width = 320
    private static let height = 240

    private static let camera = SceneCamera(
        eye: SIMD3(-380, -480, 280),
        target: SIMD3(0, 0, 32),
        sunDirection: DemoScene.sunDirection,
        sunColor: DemoScene.sunColor,
        ambientColor: DemoScene.ambientColor
    )

    /// `count` crates in a row around the origin, real bounds. Each crate
    /// gets its OWN RenderModel (no instancing collapse) so both the
    /// per-group uniform ring and the per-instance transform ring must
    /// regrow when count exceeds their capacities.
    private static func crateScene(device: any MTLDevice, count: Int) throws -> RenderScene {
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let placements = try (0 ..< count).map { index -> RenderPlacement in
            let model = Model(
                meshes: [DemoScene.boxMesh(halfWidth: 32, halfDepth: 32, height: 64)],
                materials: [Material.fallback],
                skippedShapeCount: 0
            )
            let render = try RenderModel(device: device, model: model) { _, _ in texture }
            let bounds = try #require(ModelBounds.containing(model: model))
            let transform = MatrixMath.translation(
                SIMD3(Float(index - count / 2) * 80, 0, 0)
            )
            return RenderPlacement(
                model: render,
                transform: transform,
                bounds: bounds.transformed(by: transform)
            )
        }
        return RenderScene(instances: placements)
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func aMinimisedWindowRunsFramesWithoutDrawing() throws {
        let device = try #require(Self.device)
        let view = OffscreenRendererFixture.pausedView(
            device: device,
            width: Self.width,
            height: Self.height
        )
        let renderer = try Renderer(
            rendering: view, scene: Self.crateScene(device: device, count: 1), camera: Self.camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.drawsToWindow = false
        let frame = renderer.frameIndex
        renderer.draw(in: view)
        #expect(renderer.frameIndex == frame, "no frame was encoded")
        #expect(view.preferredFramesPerSecond == Renderer.minimisedFramesPerSecond)
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func swapToLargerSceneRegrowsRingAndRenders() throws {
        let device = try #require(Self.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.width, height: Self.height,
            scene: Self.crateScene(device: device, count: 1),
            camera: Self.camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        #expect(renderer.drawUniformSlotCapacity == 1)
        #expect(renderer.instanceSlotCapacity == 1)

        let first = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        #expect(Self.litPixelCount(texture: first) > 0)

        // Larger scene B: 9 groups / 9 instances > capacity 1 -> both rings
        // regrow (pow2 -> 16), old rings + old scene retired while frame 1
        // may be in flight.
        try renderer.setScene(Self.crateScene(device: device, count: 9))
        #expect(renderer.drawUniformSlotCapacity == 16)
        #expect(renderer.instanceSlotCapacity == 16)
        let second = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        let firstLit = Self.litPixelCount(texture: first)
        let secondLit = Self.litPixelCount(texture: second)
        #expect(secondLit > firstLit, "9 crates should light more pixels than 1")
        #expect(renderer.lastDrawStats.drawnInstances > 1)

        // Swap A -> B -> back to a fresh small scene: retire list handles
        // consecutive swaps; render still sane.
        try renderer.setScene(Self.crateScene(device: device, count: 1))
        let third = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        #expect(Self.litPixelCount(texture: third) > 0)
    }

    /// A prop or a streamed cell replaces the scene between two pose updates.
    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func aSwapKeepsFallenBodiesAndHeadsWhereTheyLie() throws {
        let device = try #require(Self.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.width, height: Self.height,
            scene: Self.crateScene(device: device, count: 1),
            camera: Self.camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        let (corpse, head): (UInt32, UInt32) = (0x801, 0x802)
        let lying = MatrixMath.translation(SIMD3(10, 20, 5))
        renderer.scene.ragdollPoses = [corpse: ["Pelvis": lying]]
        renderer.scene.severedHeadPoses = [head: ["Head": lying]]
        let swaps = renderer.scene.swapCount

        try renderer.setScene(Self.crateScene(device: device, count: 2))

        #expect(renderer.scene.ragdollPoses[corpse]?["Pelvis"] == lying)
        #expect(renderer.scene.severedHeadPoses[head]?["Head"] == lying)
        #expect(renderer.scene.swapCount == swaps + 1)
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func swapToEmptySceneRendersClear() throws {
        let device = try #require(Self.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.width, height: Self.height,
            scene: Self.crateScene(device: device, count: 3),
            camera: Self.camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        _ = try renderer.renderOffscreen(width: Self.width, height: Self.height)

        try renderer.setScene(RenderScene(instances: []))
        let texture = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        #expect(Self.litPixelCount(texture: texture) == 0)
        #expect(renderer.lastDrawStats == SceneDrawStats())
    }

    /// A cover with no light of its own must not take the world's fog, which would paint
    /// the whole frame in the fog colour.
    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func anEmptyCoverOverAFoggyCellIsBlack() throws {
        let device = try #require(Self.device)
        let fog = FogParameters(
            nearColor: SIMD3(1, 0.5, 0.2), farColor: SIMD3(1, 0.5, 0.2),
            nearDistance: 0, farDistance: 10, power: 1, maximum: 1
        )
        let foggy = RenderLighting(
            ambientColor: SIMD3(repeating: 0.5), directionalAmbient: .black,
            directionalDirection: SIMD3(0, 0, -1), directionalColor: SIMD3(repeating: 1),
            fog: fog
        )
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.width, height: Self.height,
            scene: RenderScene(instances: [], lighting: foggy),
            camera: Self.camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        try renderer.setLoadingCover([])
        let texture = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        #expect(Self.litPixelCount(texture: texture) == 0)
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func swapCameraReseedsFreeFlyPose() throws {
        let device = try #require(Self.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.width, height: Self.height,
            scene: RenderScene(instances: []),
            camera: Self.camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )

        // Camera facing away from the crates: nothing on screen even after
        // the scene swap without a reseed...
        let behind = SceneCamera(
            eye: SIMD3(0, -2000, 100),
            target: SIMD3(0, -4000, 100),
            sunDirection: DemoScene.sunDirection,
            sunColor: DemoScene.sunColor,
            ambientColor: DemoScene.ambientColor
        )
        try renderer.setScene(Self.crateScene(device: device, count: 3), camera: behind)
        let away = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        #expect(Self.litPixelCount(texture: away) == 0)

        // ...and the crates appear once the swap hands in a framing camera.
        try renderer.setScene(Self.crateScene(device: device, count: 3), camera: Self.camera)
        let framed = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        #expect(Self.litPixelCount(texture: framed) > 0)
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func sceneCameraReseedResetsWalkPoseBeforeNextPhysicsStep() throws {
        let device = try #require(Self.device)
        let gameSession = try OffscreenRendererFixture.makeSession(
            device: device, width: Self.width, height: Self.height,
            scene: RenderScene(instances: []),
            camera: Self.camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        let renderer = gameSession.renderer
        let groundHeight = gameSession.walkController.feetPosition.z
        gameSession.walkController.update(
            camera: &gameSession.freeFlyCamera,
            input: CameraInput(dt: WalkController.fixedTimeStep),
            sampleGround: { _ in
                TerrainGroundSample(height: groundHeight, normal: SIMD3(0, 0, 1))
            }
        )
        #expect(gameSession.walkController.isGrounded)

        let destination = SceneCamera(
            eye: SIMD3(100, 200, 300),
            target: SIMD3(101, 200, 300),
            sunDirection: DemoScene.sunDirection,
            sunColor: DemoScene.sunColor,
            ambientColor: DemoScene.ambientColor
        )
        try renderer.setScene(RenderScene(instances: []), camera: destination)

        #expect(gameSession.walkController.cameraPosition == destination.eye)
        #expect(gameSession.walkController.verticalVelocity == 0)
        #expect(!gameSession.walkController.isGrounded)
    }

    @Test(.enabled(if: Self.hasMetal4Device))
    @MainActor
    func teleportCameraUsesActorOriginAsWalkFeet() throws {
        let device = try #require(Self.device)
        let gameSession = try OffscreenRendererFixture.makeSession(
            device: device, width: Self.width, height: Self.height,
            scene: RenderScene(instances: []),
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        let renderer = gameSession.renderer
        gameSession.movementMode = .walk
        let placement = PlacedReference.Placement(
            position: SIMD3(10, 20, 30),
            rotation: SIMD3(0, 0, 0.5)
        )
        try renderer.setScene(
            RenderScene(instances: []),
            camera: SceneCamera.teleport(placement: placement)
        )

        #expect(gameSession.walkController.feetPosition == placement.position)
        #expect(gameSession.freeFlyCamera.position.z == 30 + PlayerCapsule.standard.eyeHeight)
        #expect(abs(gameSession.freeFlyCamera.yaw - (.pi / 2 - 0.5)) < 0.001)
    }

    // MARK: - Helpers

    private static func litPixelCount(texture: any MTLTexture) -> Int {
        OffscreenRendererFixture.litPixelCount(OffscreenRendererFixture.pixels(of: texture))
    }
}
