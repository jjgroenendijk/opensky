// The 3D book and the item preview draw without the sun, and keep the world's ambient
// light. See docs/skyrim/ui/item-preview.md#light.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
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

    /// The six ambient colours of an interior cell; the face towards the camera looks along -Y.
    private static func ambient(
        positiveY: Float, negativeY: Float, others: Float
    ) -> DirectionalAmbientColors {
        let other = SIMD3<Float>(repeating: others)
        return DirectionalAmbientColors(
            positiveX: other, negativeX: other, positiveY: SIMD3(repeating: positiveY),
            negativeY: SIMD3(repeating: negativeY), positiveZ: other, negativeZ: other
        )
    }

    /// The green bytes of the picture's centre, where the model stands, and of its corner.
    private static func bytes(
        ambient: DirectionalAmbientColors, imageSpace: ImageSpaceParameters? = nil
    ) throws -> (model: Int, corner: Int) {
        let renderer = try makeRenderer(ambient: ambient)
        if let imageSpace {
            renderer.frameInput.imageSpace.baseline = BaselineImageSpace(
                sources: [], parameters: imageSpace
            )
        }
        return try bytes(of: renderer)
    }

    private static func bytes(of renderer: Renderer) throws -> (model: Int, corner: Int) {
        let pixels = try OffscreenRendererFixture.render(renderer, width: size, height: size)
        return (Int(pixels[(size / 2 * size + size / 2) * 4 + 1]), Int(pixels[1]))
    }

    private static func makeRenderer(ambient: DirectionalAmbientColors) throws -> Renderer {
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
            ambientColor: .zero
        )
        let lighting = RenderLighting(
            ambientColor: .zero, directionalAmbient: ambient,
            directionalDirection: SIMD3(0, 0, -1), directionalColor: SIMD3(repeating: 1), fog: nil
        )
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: size, height: size, scene: RenderScene(
                instances: [],
                lighting: lighting
            ),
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
        return renderer
    }

    /// The texture's bytes are 200. A face gets the mean of the six colours plus half the
    /// difference of its own pair, times the texture, without the world's scale of 1/1.2.
    /// The colours become linear with a power of 2.2 and the picture leaves that with the sRGB
    /// curve, so the darkest value is 35, a little under 200 times 0.2.
    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: zip([0.5, 0.8, 0.2] as [Float], [100, 160, 35])
    )
    func theSixAmbientColoursLightTheModel(positiveY: Float, expected: Int) throws {
        let lit = try Self.bytes(
            ambient: Self.ambient(positiveY: positiveY, negativeY: 1 - positiveY, others: 0.5)
        )
        #expect(abs(lit.model - expected) <= 2, "\(lit.model) instead of \(expected)")
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theDirectionalLightDoesNotReachTheModel() throws {
        #expect(try Self.bytes(ambient: .black).model == 0)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theImageSpaceDoesNotChangeTheModel() throws {
        let even = Self.ambient(positiveY: 0.5, negativeY: 0.5, others: 0.5)
        var fade = ImageSpaceParameters.neutral
        fade.contrast = 2
        fade.fade = SIMD4(1, 1, 1, 1)
        let plain = try Self.bytes(ambient: even)
        let faded = try Self.bytes(ambient: even, imageSpace: fade)
        #expect(faded.corner == 255, "the world fades to white")
        #expect(faded.model == plain.model)
    }

    /// See docs/skyrim/ui/item-preview.md#in-each-menu.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theMagicMenusMovieCoversTheModel() throws {
        let renderer = try Self.makeRenderer(
            ambient: Self.ambient(positiveY: 0.5, negativeY: 0.5, others: 0.5)
        )
        var plate = SWFDisplayFixture.Place2()
        plate.depth = 1
        plate.characterId = 1
        try renderer.setSWFMovie(SWFMovieScene(movie: SWFDisplayFixture.movie(tags: [
            SWFDisplayFixture.rectangleShapeTag(
                characterId: 1, width: 20000, height: 20000,
                color: SWFColor(red: 0, green: 200, blue: 0, alpha: 255)
            ),
            SWFDisplayFixture.placeObject2Tag(plate), SWFDisplayFixture.showFrameTag
        ])))
        #expect(try abs(Self.bytes(of: renderer).model - 100) <= 2, "the model covers the movie")
        renderer.isBookModelUnderMenu = true
        #expect(try abs(Self.bytes(of: renderer).model - 200) <= 2)
        try renderer.setBookModel(nil, pages: nil)
        #expect(!renderer.isBookModelUnderMenu)
    }
}
