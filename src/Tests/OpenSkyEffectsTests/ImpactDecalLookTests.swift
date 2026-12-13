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

    @Test func aDecalWithoutALayerOrANormalMap() {
        let decal = ImpactDecal(diffusePath: "effects\\scorch.dds", decal: Self.size)
        #expect(decal.layerLook == nil)
        #expect(decal.look?.isLit == false)
    }
}
