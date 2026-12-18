// What one decal hands the shader: its box depth, the shared angle cosine, and its parallax.

@testable import OpenSkyEffects
@testable import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyShaderTypes
import Testing

@MainActor
struct EffectDecalBatchesTests {
    @Test func aWorldDecalCarriesItsDepthTheAngleAndItsParallax() throws {
        var look = try #require(DecalLook(
            texture: "textures/decals/scorch.dds",
            decal: DecalData(width: 16 ... 16, height: 16 ... 16, depth: 12, flags: .noSubtextures)
        ))
        look.heightTexture = "textures/decals/scorch_p.dds"
        look.parallaxScale = 2
        look.parallaxPasses = 6
        var runtime = DecalRuntime()
        runtime.place(look, at: .zero, normal: SIMD3(0, 0, 1), angle: 60)
        let decal = try #require(runtime.decals.first)
        let world = EffectDecalBatches.instance(decal, onSkin: false, angle: runtime.angleCosine)
        #expect(world.center.w == 12)
        #expect(abs(world.surface.x - 0.5) < 1e-5)
        #expect(world.surface.y == 2 && world.surface.z == 6 && world.surface.w == 1)
        let skin = EffectDecalBatches.instance(decal, onSkin: true, angle: runtime.angleCosine)
        #expect(skin.surface.x == EffectDecalBatches.noAngleTest)
        #expect(skin.center.w == 8)
    }
}
