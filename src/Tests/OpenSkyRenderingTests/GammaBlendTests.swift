// A translucent surface mixes with the colour behind it in gamma space, as the game
// stores colour: over black, a quarter-alpha box shows a quarter of its opaque value.
// Lit and effect shapes leave the mesh shader through different returns; both mix.

import Metal
import MetalKit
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
struct GammaBlendTests {
    private static let size = 64
    private static let alpha: Float = 0.25

    private static let effect = EffectShading(
        baseColor: SIMD4(1, 1, 1, 1), baseColorScale: 1, paletteTexture: nil,
        paletteColor: false, paletteAlpha: false, falloff: nil, vertexColors: false,
        vertexAlpha: false
    )

    private static func material(
        blended: Bool, effect: EffectShading?, adds: AdditiveBlend? = nil
    ) -> Material {
        Material(
            diffuseTexture: "texture", normalTexture: nil, uvOffset: .zero, uvScale: SIMD2(1, 1),
            alpha: blended ? alpha : 1, glossiness: 0, specularColor: .zero, specularStrength: 0,
            doubleSided: false, alphaBlend: blended, alphaTestThreshold: nil,
            additiveBlend: adds, effect: effect
        )
    }

    private static func opaqueGrey(device: any MTLDevice) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb, width: 1, height: 1, mipmapped: false
        )
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        let bytes: [UInt8] = [200, 200, 200, 255]
        unsafe texture.replace(
            region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: bytes, bytesPerRow: 4
        )
        return texture
    }

    /// `behind` puts an opaque effect box behind the box of the material.
    private static func centre(
        blended: Bool, effect: EffectShading? = nil, behind: Bool = false,
        adds: AdditiveBlend? = nil
    ) throws -> Int {
        let device = try #require(OffscreenRendererFixture.device)
        let texture = try opaqueGrey(device: device)
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 200, halfDepth: 200, height: 200)],
            materials: [material(blended: blended, effect: effect, adds: adds)],
            skippedShapeCount: 0
        )
        let placement = try RenderPlacement(
            model: RenderModel(device: device, model: model) { _, _ in texture },
            transform: matrix_identity_float4x4
        )
        let wall = Model(
            meshes: model.meshes, materials: [material(blended: false, effect: Self.effect)],
            skippedShapeCount: 0
        )
        let backdrop = try behind ? [RenderPlacement(
            model: RenderModel(device: device, model: wall) { _, _ in texture },
            transform: MatrixMath.translation(SIMD3(0, 500, 0))
        )] : []
        let camera = SceneCamera(
            eye: SIMD3(0, -700, 100), target: SIMD3(0, 0, 100),
            sunDirection: SceneCamera.demo.sunDirection, sunColor: SceneCamera.demo.sunColor,
            ambientColor: SIMD3(repeating: 1)
        )
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: size, height: size,
            scene: RenderScene(instances: [placement] + backdrop), camera: camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.shadowQuality = .off
        renderer.frameInput.isPaused = true
        let pixels = try OffscreenRendererFixture.render(renderer, width: size, height: size)
        let offset = (size / 2 * size + size / 2) * 4
        return Int(pixels[offset + 1])
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device), arguments: [false, true])
    func aTranslucentBoxOverBlackShowsItsAlphaTimesTheOpaqueValue(isEffect: Bool) throws {
        let shading = isEffect ? Self.effect : nil
        let opaque = try Self.centre(blended: false, effect: shading)
        let blended = try Self.centre(blended: true, effect: shading)
        #expect(opaque > 40, "the opaque box is too dark to compare: \(opaque)")
        let expected = Int((Float(opaque) * Self.alpha).rounded())
        #expect(abs(blended - expected) <= 6, "blended \(blended), expected about \(expected)")
    }

    /// The box takes a share of the wall's brightness: its stored value, 1/1.2 of that with
    /// `DEST_COLOR, ZERO`, or the mix by alpha with 1 for `DEST_COLOR, INV_SRC_ALPHA`. The wall
    /// shows 1/1.2 of the same stored value (docs/skyrim/rendering/effect-shapes.md).
    @Test(
        .enabled(if: OffscreenRendererFixture.hasMetal4Device),
        arguments: [MultiplyBlend.destinationColour, .sourceColour, .keepingFrame]
    )
    func aMultiplyingEffectDarkensTheFrame(blend: MultiplyBlend) throws {
        var shading = Self.effect
        let wall = try Float(Self.centre(blended: false, effect: shading)) / 255
        shading.multiplyBlend = blend
        let shown = try Self.centre(blended: true, effect: shading, behind: true)
        let share = switch blend {
        case .destinationColour: wall
        case .sourceColour: wall * 1.2
        case .keepingFrame: wall * 1.2 * Self.alpha + 1 - Self.alpha
        }
        let expected = Int((255 * wall * share).rounded())
        #expect(abs(shown - expected) <= 6, "shown \(shown), expected about \(expected)")
    }

    /// The stored value of the box, times its alpha, joins the stored value of the wall.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device), arguments: [false, true])
    func anAdditiveBoxAddsItsStoredValueToTheFrame(isEffect: Bool) throws {
        let shading = isEffect ? Self.effect : nil
        let own = try Self.centre(blended: false, effect: shading)
        let wall = try Self.centre(blended: false, effect: Self.effect)
        let shown = try Self.centre(
            blended: true,
            effect: shading,
            behind: true,
            adds: .sourceAlpha
        )
        let expected = min(255, wall + Int((Float(own) * Self.alpha).rounded()))
        #expect(abs(shown - expected) <= 6, "shown \(shown), expected about \(expected)")
    }
}
