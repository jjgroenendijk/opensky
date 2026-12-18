// An impact decal's look: lit only with a normal map, its specular, and its ENAM layer.

@testable import OpenSkyAudio
@testable import OpenSkyEffects
@testable import OpenSkyFormatsESM
import OpenSkyRenderCore
import Testing

struct ImpactDecalLookTests {
    private static let size = DecalData(width: 8 ... 8, height: 8 ... 8)

    @Test func aDecalWithANormalMapIsLitAndItsLayerKeepsTheSpecular() throws {
        var decal = ImpactDecal(
            diffusePath: "effects\\scorch.dds", decal: Self.size,
            normalPath: "effects\\scorch_n.dds"
        )
        decal.specularShininess = 30
        decal.layer = DecalLayer(diffusePath: "effects\\soot.dds")
        let look = try #require(decal.look)
        #expect(look.isLit)
        #expect(look.specular == 30)
        let layer = try #require(decal.layerLook)
        #expect(!layer.isLit)
        #expect(layer.specular == 30)
    }

    /// A lit decal with a height map has parallax: occlusion with the `DODT` flag, plain
    /// without it. Its box reaches the `DODT` depth.
    @Test func aHeightMapGivesALitDecalParallax() throws {
        let data = DecalData(
            width: 8 ... 8, height: 8 ... 8, depth: 12, parallax: (scale: 2, passes: 6),
            flags: .parallax
        )
        var decal = ImpactDecal(
            diffusePath: "effects\\scorch.dds", decal: data, normalPath: "effects\\scorch_n.dds"
        )
        decal.heightPath = "effects\\scorch_p.dds"
        let look = try #require(decal.look)
        #expect(look.depth == 12 && look.parallaxScale == 2 && look.parallaxPasses == 6)
        #expect(look.parallaxMode == 2)
        var plain = look
        plain.parallaxOcclusion = false
        #expect(plain.parallaxMode == 1)
        plain.isLit = false
        #expect(plain.parallaxMode == 0)
        decal.heightPath = nil
        #expect(decal.look?.parallaxMode == 0)
    }

    @Test func aDecalWithoutALayerOrANormalMap() {
        let decal = ImpactDecal(diffusePath: "effects\\scorch.dds", decal: Self.size)
        #expect(decal.layerLook == nil)
        #expect(decal.look?.isLit == false)
    }
}
