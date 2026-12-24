// The 3D book and the item preview draw without the sun, and keep the world's ambient
// light. See docs/skyrim/ui/item-preview.md#light.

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
struct BookModelAmbientTests {
    private static let size = 64

    private final class StillRig: RenderRig {
        let render: RenderScene

        init(_ render: RenderScene) {
            self.render = render
        }

        func publishAnimation(enabled _: Bool) -> Int {
            0
        }
    }

    private static func centre(ambient: Float) throws -> Int {
        let device = try #require(OffscreenRendererFixture.device)
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let material = Material(
            diffuseTexture: "texture", normalTexture: nil, uvOffset: .zero, uvScale: SIMD2(1, 1),
            alpha: 1, glossiness: 0, specularColor: .zero, specularStrength: 0,
            doubleSided: false, alphaBlend: false, alphaTestThreshold: nil, effect: nil
        )
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 200, halfDepth: 200, height: 200)],
            materials: [material], skippedShapeCount: 0
        )
        let box = try RenderPlacement(
            model: RenderModel(device: device, model: model) { _, _ in texture },
            transform: matrix_identity_float4x4
        )
        let camera = SceneCamera(
            eye: SIMD3(0, -700, 100), target: SIMD3(0, 0, 100),
            sunDirection: SceneCamera.demo.sunDirection, sunColor: SceneCamera.demo.sunColor,
            ambientColor: SIMD3(repeating: ambient)
        )
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: size, height: size, scene: RenderScene(instances: []),
            camera: camera, shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.shadowQuality = .off
        renderer.frameInput.isPaused = true
        try renderer.setBookModel(StillRig(RenderScene(instances: [box])), pages: nil)
        renderer.bookModelCamera = BookModelCamera(
            viewProjection: MatrixMath.perspective(
                fovYRadians: 1, aspectRatio: 1, nearZ: 10, farZ: 2000
            ) * MatrixMath.lookAt(eye: camera.eye, target: camera.target, up: SIMD3(0, 0, 1)),
            eye: camera.eye, forward: SIMD3(0, 1, 0), right: SIMD3(1, 0, 0), up: SIMD3(0, 0, 1)
        )
        let pixels = try OffscreenRendererFixture.render(renderer, width: size, height: size)
        return Int(pixels[(size / 2 * size + size / 2) * 4 + 1])
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theWorldsAmbientColoursLightTheModel() throws {
        let dark = try Self.centre(ambient: 0)
        let lit = try Self.centre(ambient: 1)
        #expect(lit > dark + 40, "ambient 0 gives \(dark), ambient 1 gives \(lit)")
    }
}
