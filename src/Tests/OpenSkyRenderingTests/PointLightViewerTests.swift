// A light fades with its distance to the eye of the frame. The scene camera stays where the
// last load put it, which can be far away. Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyShaderTypes
import OpenSkyTagsTesting
import simd
import Testing

@Suite(
    .tags(.gpu), .unlessPlanSkips(.gpu), .enabled(if: OffscreenRendererFixture.hasMetal4Device)
)
@MainActor
struct PointLightViewerTests {
    private let far = SIMD3<Float>(50000, 0, 0)

    private func makeRenderer() throws -> Renderer {
        let device = try #require(OffscreenRendererFixture.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: 64, height: 64,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.camera = SceneCamera(
            eye: far, target: .zero, sunDirection: SceneCamera.defaultSunDirection,
            sunColor: .one, ambientColor: .zero
        )
        return renderer
    }

    private func light(at position: SIMD3<Float>) -> RenderPointLight {
        RenderPointLight(position: position, radius: 500, color: .one, falloffExponent: 1)
    }

    /// The red of the one light that reaches a draw at `place`.
    private func red(_ renderer: Renderer, at place: SIMD3<Float>) throws -> Float {
        let range = renderer.writePointLights(reaching: SIMD4(place, 10), slot: 0, draw: 0)
        try #require(range.count == 1)
        return unsafe renderer.pointLightBuffer.contents()
            .load(fromByteOffset: range.byteOffset, as: PointLightUniform.self).colorFalloff.x
    }

    /// The title logo stood black once a world had loaded behind it.
    @Test func aCoversLightsShineWhereverTheWorldsCameraIs() throws {
        let renderer = try makeRenderer()
        try renderer.setLoadingScene(LoadingCoverScene(
            placements: [], pointLights: [light(at: .zero)],
            camera: LoadingCoverCamera(
                view: FreeFlyCamera(position: SIMD3(0, 600, 0), yaw: 0, pitch: 0),
                horizontalFieldOfView: 0.3, clipPlanes: CameraClipPlanes(near: 15, far: 20480)
            )
        ))
        renderer.adoptFrameInput(renderer.frameInput)
        #expect(try red(renderer, at: .zero) == 1)
    }

    @Test func aWorldLightFollowsTheWalkingPlayer() throws {
        let renderer = try makeRenderer()
        renderer.scene = RenderScene(
            instances: [], pointLights: [light(at: .zero), light(at: far)]
        )
        renderer.frameInput.view.position = SIMD3(0, 600, 0)
        #expect(try red(renderer, at: .zero) == 1)
        #expect(try red(renderer, at: far) == 0, "the place of the last load is far away")
    }
}
