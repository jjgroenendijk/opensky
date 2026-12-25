// An actor is culled by the sphere around its posed bones, placed where the actor is drawn
// now, and a rider `SetVehicle` seated draws at scale 1 (docs/skyrim/rendering/actor-culling.md).
// Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct RendererActorPoseBoundsTests {
    private static let size = 64
    private static let reference: UInt32 = 0x0000_0300
    /// The actor's placement, scaled as a tall NPC is.
    private static let placement = MatrixMath.placement(
        position: SIMD3(500, 0, 0), rotation: .zero, scale: 1.5
    )
    private static let cube = ModelBounds(min: SIMD3(repeating: -40), max: SIMD3(repeating: 40))

    private static func makeRenderer() throws -> Renderer {
        let device = try #require(OffscreenRendererFixture.device)
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 20, halfDepth: 20, height: 40)],
            materials: [Material.fallback],
            skippedShapeCount: 0
        )
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let render = try RenderModel(device: device, model: model) { _, _ in texture }
        let scene = RenderScene(instances: [RenderPlacement(
            model: render,
            transform: placement,
            bounds: cube.transformed(by: placement),
            referenceFormID: reference,
            layer: .actors
        )])
        return try OffscreenRendererFixture.makeRenderer(
            device: device, width: size, height: size, scene: scene,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
    }

    private static func instance(of renderer: Renderer) throws -> DrawInstance {
        try #require(renderer.scene.opaque.first?.instances.first)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aPosedActorIsCulledByItsBoneSphere() throws {
        let renderer = try Self.makeRenderer()
        let instance = try Self.instance(of: renderer)
        #expect(renderer.drawn(instance).bounds == Self.cube.transformed(by: Self.placement))

        let seated = BoundingSphere(center: SIMD3(-33.5, -199.6, 138.8), radius: 60)
        renderer.actorPoseBounds = [Self.reference: seated]
        #expect(renderer.drawn(instance).bounds == seated.transformed(by: Self.placement).box)

        let carried = MatrixMath.translation(SIMD3(0, 1000, 0))
        renderer.frameInput.instancePoses.vehiclePoses = [Self.reference: carried]
        renderer.mergeInstanceDeltas()
        let live = try #require(renderer.instanceDeltas[Self.reference]) * Self.placement
        #expect(renderer.drawn(instance).bounds == seated.transformed(by: live).box)
    }

    /// The actor camera fade moves an actor's drawn alpha only while its bone sphere is in
    /// the view, and starts again for a new model.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theCameraFadeAsksWhetherAnActorIsDrawn() throws {
        let renderer = try Self.makeRenderer()
        renderer.actorPoseBounds = [
            Self.reference: BoundingSphere(center: .zero, radius: 60)
        ]
        // The identity projection shows only x and y from -1 to 1 and z from 0 to 1.
        let frustum = Frustum(viewProjection: matrix_identity_float4x4)
        #expect(renderer.actorDrawing(in: frustum)(Self.reference) == .outOfView)
        #expect(renderer.actorDrawing(in: frustum)(0x999) == .noModel)

        renderer.frameInput.instancePoses.scriptedPoses = [
            Self.reference: matrix_identity_float4x4
        ]
        renderer.mergeInstanceDeltas()
        #expect(renderer.actorDrawing(in: frustum)(Self.reference) == .inView)

        renderer.actorPoseBounds = [:]
        #expect(renderer.actorDrawing(in: frustum)(Self.reference) == .inView)
    }

    /// A fading object has no bones, so its box says whether it is drawn.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aReferenceWithoutBonesIsDrawnWhereItsBoxIs() throws {
        let renderer = try Self.makeRenderer()
        renderer.projectionMatrix = MatrixMath.perspective(
            fovYRadians: 1, aspectRatio: 1, nearZ: 10, farZ: 100_000
        )
        #expect(renderer.drawing(of: 0x999) == .noModel)
        let camera = renderer.viewCamera
        for (distance, drawing) in [
            (Float(200), ActorCameraFade.Drawing.inView), (-10000, .outOfView)
        ] {
            renderer.frameInput.instancePoses.scriptedPoses = [
                Self.reference: MatrixMath.translation(
                    camera.position + camera.forward * distance
                )
            ]
            renderer.mergeInstanceDeltas()
            #expect(renderer.drawing(of: Self.reference) == drawing)
        }
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aBoardedRiderDrawsAtScaleOne() throws {
        let renderer = try Self.makeRenderer()
        let instance = try Self.instance(of: renderer)
        let seat = MatrixMath.translation(SIMD3(0, 1000, 0))
        renderer.frameInput.instancePoses.vehiclePoses = [Self.reference: seat]

        renderer.mergeInstanceDeltas()
        let scaled = renderer.drawn(instance).modelMatrix
        #expect(abs(simd_length(scaled.columns.0) - 1.5) < 1e-4)

        renderer.frameInput.instancePoses.unscaledVehicleRiders = [Self.reference]
        renderer.mergeInstanceDeltas()
        let unscaled = renderer.drawn(instance).modelMatrix
        #expect(abs(simd_length(unscaled.columns.0) - 1) < 1e-4)
        #expect(simd_distance(unscaled.columns.3, seat.columns.3) < 1e-3)
    }
}
