// What a surface override does to the face shapes of a model
// (docs/skyrim/formats/nif-materials.md#skin-and-face-tints).

@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct ModelSurfaceFaceTests {
    private static let plain = Material(
        diffuseTexture: "textures/plain.dds", normalTexture: nil, uvOffset: .zero,
        uvScale: SIMD2(1, 1), alpha: 1, glossiness: 80, specularColor: SIMD3(1, 1, 1),
        specularStrength: 1, doubleSided: false, alphaBlend: false, alphaTestThreshold: nil
    )

    private static func face(tintTexture: String?) -> Material {
        Material(
            diffuseTexture: "textures/head.dds", normalTexture: nil, uvOffset: .zero,
            uvScale: SIMD2(1, 1), alpha: 1, glossiness: 80, specularColor: SIMD3(1, 1, 1),
            specularStrength: 1, doubleSided: false, alphaBlend: false,
            alphaTestThreshold: nil, tintTexture: tintTexture, isFaceGen: true
        )
    }

    /// A worn face shape becomes skin, but it keeps its own textures.
    @Test func aWornFaceShapeDrawsAsSkin() {
        let face = Self.face(tintTexture: nil)
        let model = Model(meshes: [], materials: [face], skippedShapeCount: 0)
        let textures = ModelSurfaceOverride.SkinTextures(
            diffuse: "textures/body.dds", normal: nil, lightMask: nil, specular: nil
        )
        let surface = ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil, skinTextures: textures
        )
        let tone = SIMD3<Float>(0.5, 0.4, 0.3)
        let worn = ModelSurfaceOverride.worn(surface, skinTone: tone)?.applied(to: model)
        #expect(worn?.materials[0].tintsSkin == true)
        #expect(worn?.materials[0].isFaceGen == false)
        #expect(worn?.materials[0].shading.tintColor == tone)
        #expect(worn?.materials[0].diffuseTexture == "textures/head.dds")
        let untoned = ModelSurfaceOverride.worn(surface, skinTone: nil)?.applied(to: model)
        #expect(untoned?.materials[0].isFaceGen == true)
    }

    /// Only a face takes the face tint and detail map; its detail step turns on with the map.
    @Test func aFaceTintReachesOnlyTheFaceShapes() {
        let face = Self.face(tintTexture: "textures/named.dds")
        let model = Model(
            meshes: [], materials: [Self.plain, face], skippedShapeCount: 0
        )
        let surface = ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil,
            detailTexture: "textures/detail.dds", faceTintTexture: "textures/npc.dds"
        )
        var untinted = surface
        untinted.faceTintTexture = nil
        #expect(surface.cacheKey != untinted.cacheKey)
        let result = surface.applied(to: model)
        #expect(result.materials[0].tintTexture == nil)
        #expect(result.materials[0].shading.detailTexture == nil)
        #expect(result.materials[1].tintTexture == "textures/npc.dds")
        #expect(result.materials[1].diffuseTexture == "textures/head.dds")
        #expect(result.materials[1].shading.terms.contains(.faceDetail))
    }
}
