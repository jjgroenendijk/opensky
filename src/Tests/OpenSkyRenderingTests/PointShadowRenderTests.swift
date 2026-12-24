// A shadow light over a floor, drawn offscreen: each box puts its shadow where a ray from the
// light meets the floor, in every paraboloid view
// (docs/skyrim/rendering/shadows.md#the-paraboloid-map). Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct PointShadowRenderTests {
    private static let canvas = OffscreenCanvas(width: 480, height: 360, shaders: .packageFixture)
    private static let light = SIMD3<Float>(0, 0, 400)
    /// The boxes hang from 110 to 190; the ray through a box's middle meets the floor at 1.6
    /// times its offset.
    private static let boxes: [SIMD3<Float>] = [SIMD3(100, 0, 110), SIMD3(-100, 50, 110)]
    private static let shadows: [SIMD3<Float>] = [SIMD3(160, 0, 0), SIMD3(-160, 80, 0)]
    private static let open: [SIMD3<Float>] = [SIMD3(160, 200, 0), SIMD3(-160, -120, 0)]

    private static let camera = SceneCamera(
        eye: SIMD3(0, -600, 900), target: .zero, sunDirection: SIMD3(0, 0, -1),
        sunColor: .zero, ambientColor: .zero
    )

    private static func scene(
        _ shape: PointShadowShape, box looks: BoxLook, device: any MTLDevice
    ) throws -> RenderScene {
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        func model(
            _ mesh: Mesh, _ material: Material = .fallback
        ) throws -> (render: RenderModel, bounds: ModelBounds) {
            let source = Model(meshes: [mesh], materials: [material], skippedShapeCount: 0)
            return try (
                RenderModel(device: device, model: source) { _, _ in texture },
                #require(ModelBounds.containing(model: source))
            )
        }
        func place(
            _ model: (render: RenderModel, bounds: ModelBounds), at offset: SIMD3<Float>
        ) -> RenderPlacement {
            let transform = MatrixMath.translation(offset)
            return RenderPlacement(
                model: model.render, transform: transform,
                bounds: model.bounds.transformed(by: transform)
            )
        }
        // Small tiles: the map bends at the vertices only.
        let tile = try model(DemoScene.planeMesh(halfSize: 25, uvRepeat: 1))
        let box = try model(looks.mesh, looks.material)
        let floor = (0 ..< 400).map { index in
            place(tile, at: SIMD3(
                Float(index % 20) * 50 - 475, Float(index / 20) * 50 - 475, 0
            ))
        }
        var lamp = RenderPointLight(
            position: light, radius: 1500, color: SIMD3(repeating: 1.5), falloffExponent: 1,
            castsShadows: true, shadowDepthBias: 30
        )
        lamp.shadowShape = shape
        return RenderScene(
            instances: floor + (looks.places ?? boxes).map { place(box, at: $0) },
            lighting: RenderLighting(
                ambientColor: SIMD3(repeating: 0.05), directionalAmbient: .black,
                directionalDirection: SIMD3(0, 0, -1), directionalColor: .zero, fog: nil
            ),
            pointLights: [lamp]
        )
    }

    /// The brightness lost to the light's shadow at each point, 0 to 1.
    private static func lost(
        _ shape: PointShadowShape, box: BoxLook = BoxLook(),
        camera: SceneCamera = PointShadowRenderTests.camera,
        at points: [SIMD3<Float>]
    ) throws -> [Float] {
        let (device, library) = try canvas.resources()
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: canvas.width, height: canvas.height,
            scene: scene(shape, box: box, device: device), camera: camera, shaderLibrary: library
        )
        let shaded = try canvas.render(renderer)
        #expect(renderer.pointShadowLightCount == 1)
        renderer.pointLightShadowsEnabled = false
        let plain = try canvas.render(renderer)
        return try points.map { point in
            let pixel = try #require(OffscreenRendererFixture.project(
                point, camera: camera, width: canvas.width, height: canvas.height
            ))
            let offset = (pixel.y * canvas.width + pixel.x) * 4 + 1
            try #require(plain[offset] > 40)
            return 1 - Float(shaded[offset]) / Float(plain[offset])
        }
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aHemisphereLightCastsEachBoxOnTheFloor() throws {
        let down = PointShadowAxes(forward: SIMD3(0, 0, -1), up: SIMD3(0, 1, 0))
        let lost = try Self.lost(.hemisphere(down), at: Self.shadows + Self.open)
        #expect(lost[0] > 0.5 && lost[1] > 0.5)
        #expect(abs(lost[2]) < 0.05 && abs(lost[3]) < 0.05)
    }

    /// The light's own +X splits the floor, so each box casts into another view.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func anOmniLightCastsIntoBothViews() throws {
        let lost = try Self.lost(.omni(.world), at: Self.shadows + Self.open)
        #expect(lost[0] > 0.5 && lost[1] > 0.5)
        #expect(abs(lost[2]) < 0.05 && abs(lost[3]) < 0.05)
    }

    /// The `Cast_Shadows` flag counts for the sun only.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aBoxWithoutTheFlagStillCasts() throws {
        let lost = try Self.lost(.omni(.world), box: BoxLook(castsShadows: false), at: Self.shadows)
        #expect(lost.allSatisfy { $0 > 0.5 })
    }

    /// The texture is opaque, so only the vertex alpha of 0.3 falls below the threshold.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theVertexAlphaCutsTheShadow() throws {
        let cut = BoxLook(vertexAlpha: 0.3, threshold: 0.5)
        #expect(try Self.lost(.omni(.world), box: cut, at: Self.shadows).allSatisfy {
            abs($0) < 0.05
        })
        let kept = BoxLook(vertexAlpha: 0.7, threshold: 0.5)
        #expect(try Self.lost(.omni(.world), box: kept, at: Self.shadows).allSatisfy { $0 > 0.5 })
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func whatIsBehindAHemisphereLightIsFullyLit() throws {
        let away = PointShadowAxes(forward: SIMD3(0, 0, 1), up: SIMD3(0, 1, 0))
        let lost = try Self.lost(.hemisphere(away), at: Self.shadows + Self.open)
        #expect(lost.allSatisfy { abs($0) < 0.05 })
    }

    /// The light looks along +X, so a floor point's X is its distance in front of the plane.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theShadowReachesOneUnitBehindTheLightsPlane() throws {
        let near = SceneCamera(
            eye: SIMD3(-1, 60, 12), target: SIMD3(-1, 80, 0), sunDirection: SIMD3(0, 0, -1),
            sunColor: .zero, ambientColor: .zero
        )
        let lost = try Self.lost(
            .hemisphere(.world), box: BoxLook(places: [SIMD3(0, 50, 110)]), camera: near,
            at: [SIMD3(-0.5, 80, 0), SIMD3(-1.5, 80, 0)]
        )
        #expect(lost[0] > 0.5)
        #expect(abs(lost[1]) < 0.05)
    }
}

/// How the boxes of the scene are made.
private struct BoxLook {
    /// Nil hangs the boxes of the suite.
    var places: [SIMD3<Float>]?
    var castsShadows = true
    var vertexAlpha: Float = 1
    var threshold: Float?

    var mesh: Mesh {
        let box = DemoScene.boxMesh(halfWidth: 40, halfDepth: 40, height: 80)
        return Mesh(
            name: box.name, transform: box.transform, positions: box.positions,
            normals: box.normals, tangents: [], bitangents: [], uvs: box.uvs,
            colors: box.positions.map { _ in SIMD4(1, 1, 1, vertexAlpha) },
            indices: box.indices, materialSlot: 0
        )
    }

    var material: Material {
        var state = MaterialDrawState()
        state.castsShadows = castsShadows
        return Material(
            diffuseTexture: nil, normalTexture: nil, uvOffset: .zero, uvScale: SIMD2(1, 1),
            alpha: 1, glossiness: 80, specularColor: .zero, specularStrength: 0,
            doubleSided: false, alphaBlend: false, alphaTestThreshold: threshold, drawState: state
        )
    }
}
