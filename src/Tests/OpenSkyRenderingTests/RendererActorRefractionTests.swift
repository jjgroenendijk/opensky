// An invisible actor shows as bent light: its shapes leave the scene and move the picture
// behind them (docs/skyrim/camera/actor-camera-fade.md#refraction). Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTagsTesting
import simd
import Testing

/// A pose of no bones that gives the actor its sphere in each frame.
nonisolated private final class StillPose: SharedPoseAnimation {
    let actorFormID: UInt32
    let poseBound: BoundingSphere?
    let posesSeveredHead = false
    let poseParents: [Int] = []

    init(actorFormID: UInt32, poseBound: BoundingSphere) {
        self.actorFormID = actorFormID
        self.poseBound = poseBound
    }

    var sharedClipKey: ObjectIdentifier {
        ObjectIdentifier(self)
    }

    func update(at _: Float) -> Int {
        0
    }

    func sampleSharedPose(at _: Float) -> SkeletonPose? {
        SkeletonPose(bones: SkeletonBoneIndex(names: []), matrices: [])
    }

    func apply(_: SkeletonPose, updating _: inout Set<ObjectIdentifier>) -> Int {
        0
    }
}

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct RendererActorRefractionTests {
    private static let width = 960
    private static let height = 320
    private static let reference: UInt32 = 0x0000_0300
    private static let camera = SceneCamera(
        eye: SIMD3(0, -100, 50), target: SIMD3(0, 0, 50),
        sunDirection: DemoScene.sunDirection, sunColor: DemoScene.sunColor,
        ambientColor: DemoScene.ambientColor
    )

    /// A panel that faces the camera, with its normals leaning to the right.
    private static func panel(
        halfWidth: Float, drawState: MaterialDrawState = .standard
    ) -> Model {
        let flat = DemoScene.panelMesh(halfWidth: halfWidth, height: 100)
        let lean = simd_normalize(SIMD3<Float>(1, -1, 0))
        let mesh = Mesh(
            name: "Panel", transform: flat.transform, positions: flat.positions,
            normals: Array(repeating: lean, count: 4), tangents: [], bitangents: [],
            uvs: flat.uvs, colors: [], indices: flat.indices, materialSlot: 0
        )
        let material = Material(
            diffuseTexture: nil, normalTexture: nil, uvOffset: .zero, uvScale: SIMD2(1, 1),
            alpha: 1, glossiness: 80, specularColor: .zero, specularStrength: 0,
            doubleSided: false, alphaBlend: false, alphaTestThreshold: nil, drawState: drawState
        )
        return Model(meshes: [mesh], materials: [material], skippedShapeCount: 0)
    }

    private static func placement(
        _ model: Model, at position: SIMD3<Float>, reference: UInt32, device: any MTLDevice
    ) throws -> RenderPlacement {
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let transform = MatrixMath.translation(position)
        let bounds = try #require(ModelBounds.containing(model: model))
        return try RenderPlacement(
            model: RenderModel(device: device, model: model) { _, _ in texture },
            transform: transform, bounds: bounds.transformed(by: transform),
            referenceFormID: reference, layer: reference == 0 ? .statics : .actors
        )
    }

    /// A light wall that ends in the middle of the screen, and the actor in front of its edge.
    private static func render(
        look: ActorCameraFade.Look?, showsActor: Bool = true, distance: Float = 0,
        drawState: MaterialDrawState = .standard
    ) throws -> (pixels: [UInt8], renderer: Renderer) {
        let device = try #require(OffscreenRendererFixture.device)
        var instances = try [placement(
            panel(halfWidth: 100), at: SIMD3(-100, 20, 0), reference: 0, device: device
        )]
        if showsActor {
            try instances.append(placement(
                panel(halfWidth: 30, drawState: drawState), at: .zero,
                reference: reference, device: device
            ))
        }
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: width, height: height,
            scene: RenderScene(instances: instances, animations: [StillPose(
                actorFormID: reference,
                // The centre sets the distance fade; the size keeps the actor in the view.
                poseBound: BoundingSphere(
                    center: SIMD3(0, distance, 0), radius: distance + 200
                )
            )]), camera: camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.frameInput.actorLooks = look.map { [reference: $0] } ?? [:]
        let pixels = try OffscreenRendererFixture.render(renderer, width: width, height: height)
        return (pixels, renderer)
    }

    private static var refracted: ActorCameraFade.Look {
        var look = ActorCameraFade.Look()
        look.refraction = 1
        return look
    }

    private static func brightness(_ pixels: [UInt8], x: Int) -> Int {
        Int(pixels[(height / 2 * width + x) * 4 + 1])
    }

    /// The picture reads from the left where the surface leans to the right, so the wall
    /// reaches past its edge there.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aRefractedActorMovesThePictureBehindIt() throws {
        let empty = try Self.render(look: nil, showsActor: false)
        let solid = try Self.render(look: nil)
        let bent = try Self.render(look: Self.refracted)
        let edge = Self.width / 2
        let wall = Self.brightness(empty.pixels, x: edge - 20)
        let sky = Self.brightness(empty.pixels, x: edge + 20)
        #expect(abs(wall - sky) > 30)
        #expect(OffscreenRendererFixture.changedPixels(empty.pixels, solid.pixels) > 10000)
        #expect(abs(Self.brightness(bent.pixels, x: edge + 2) - wall) < 8)
        #expect(abs(Self.brightness(bent.pixels, x: edge + 20) - sky) < 8)
        let moved = OffscreenRendererFixture.changedPixels(empty.pixels, bent.pixels)
        #expect(moved > 0 && moved < 5000)
        #expect(bent.renderer.actorRefractionStrengths == [Self.reference: 1])
        #expect(solid.renderer.actorRefractionStrengths.isEmpty)
    }

    /// Past the end of the distance fade nothing of the actor shows, but a shape with the
    /// "no fade" flag still bends.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aFarRefractedActorShowsNothing() throws {
        let empty = try Self.render(look: nil, showsActor: false)
        let far = try Self.render(look: Self.refracted, distance: 100_000)
        #expect(OffscreenRendererFixture.changedPixels(empty.pixels, far.pixels) == 0)
        #expect(far.renderer.actorRefractionStrengths == [Self.reference: 0])
        var unfading = MaterialDrawState.standard
        unfading.neverFades = true
        let kept = try Self.render(
            look: Self.refracted, distance: 100_000, drawState: unfading
        )
        #expect(OffscreenRendererFixture.changedPixels(empty.pixels, kept.pixels) > 0)
    }
}
