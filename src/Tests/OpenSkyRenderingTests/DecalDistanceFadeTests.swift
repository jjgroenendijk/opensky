// A lit decal shape goes before the object it lies on, on both culling paths, and the flag
// `No_Fade` keeps it (docs/skyrim/rendering/object-fade.md#decal-shapes).

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct DecalDistanceFadeTests {
    private static let size = 64
    /// A sphere of radius 1000 around each box: it stays until 6300 units, a decal until 3600.
    private static let halfBounds = SIMD3<Float>(repeating: 1000 / Float(3).squareRoot())

    private static func scene(device: any MTLDevice, neverFades: Bool) throws -> RenderScene {
        var state = MaterialDrawState()
        state.decal = true
        state.neverFades = neverFades
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 100, halfDepth: 100, height: 200)],
            materials: [Material(
                diffuseTexture: "texture", normalTexture: nil, uvOffset: .zero,
                uvScale: SIMD2(1, 1), alpha: 1, glossiness: 0, specularColor: .zero,
                specularStrength: 0, doubleSided: false, alphaBlend: false,
                alphaTestThreshold: 0.5, drawState: state
            )],
            skippedShapeCount: 0
        )
        let render = try RenderModel(device: device, model: model) { _, _ in texture }
        return RenderScene(instances: [Float(1000), 5000].map { distance in
            let centre = SIMD3<Float>(0, distance, 0)
            return RenderPlacement(
                model: render, transform: MatrixMath.translation(centre),
                bounds: ModelBounds(min: centre - halfBounds, max: centre + halfBounds)
            )
        })
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device), arguments: [false, true])
    func bothPathsDropAFarDecalWithoutNoFade(neverFades: Bool) throws {
        let device = try #require(OffscreenRendererFixture.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.size, height: Self.size,
            scene: Self.scene(device: device, neverFades: neverFades),
            camera: SceneCamera(
                eye: SIMD3(0, 0, 100), target: SIMD3(0, 1000, 100),
                sunDirection: SceneCamera.demo.sunDirection, sunColor: SceneCamera.demo.sunColor,
                ambientColor: SIMD3(repeating: 1)
            ),
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.shadowQuality = .off
        renderer.referenceFades = ReferenceFadeDistances(actors: 1, items: 1, objects: 1)
        let expected = neverFades ? 2 : 1
        renderer.gpuCullingEnabled = false
        _ = try renderer.renderOffscreen(width: Self.size, height: Self.size)
        #expect(renderer.lastDrawStats.drawnInstances == expected)
        renderer.gpuCullingEnabled = true
        _ = try renderer.renderOffscreen(width: Self.size, height: Self.size)
        #expect(renderer.lastFrameGPUCullCounts().cameraVisible == expected)
    }
}
