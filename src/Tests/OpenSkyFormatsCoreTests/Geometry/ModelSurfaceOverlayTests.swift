// The second pass of an overlay directional material: the saved look on the shape's own
// geometry and normal map (docs/skyrim/rendering/surface-shading.md#directional-materials).

@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct ModelSurfaceOverlayTests {
    private static func material(
        _ name: String, blend: Bool = false, cutoff: Float? = nil,
        drawState: MaterialDrawState = .standard
    ) -> Material {
        var shading = SurfaceShading()
        shading.terms = [.modelSpaceNormals]
        return Material(
            diffuseTexture: "\(name)_d.dds", normalTexture: "\(name)_n.dds",
            uvOffset: SIMD2(0.5, 0), uvScale: SIMD2(2, 2), alpha: 1, glossiness: 80,
            specularColor: SIMD3(1, 1, 1), specularStrength: 1, doubleSided: false,
            alphaBlend: blend, alphaTestThreshold: cutoff, shading: shading, drawState: drawState
        )
    }

    /// One mesh for each material slot in `slots`.
    private static func model(_ materials: [Material], slots: [Int]) -> Model {
        Model(
            meshes: slots.map { slot in
                Mesh(
                    name: "Shape\(slot)", transform: matrix_identity_float4x4,
                    positions: [.zero, SIMD3(1, 0, 0)], normals: [], tangents: [],
                    bitangents: [], uvs: [], colors: [], indices: [0, 1, 0], materialSlot: slot
                )
            },
            materials: materials, skippedShapeCount: 0
        )
    }

    private static let surface: ModelSurfaceOverride = {
        var shading = SurfaceShading()
        shading.terms = [.emissive, .glowMap]
        shading.emissiveColor = SIMD3(0, 1, 0)
        shading.glowTexture = "ice_g.dds"
        var surface = ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil,
            projected: ProjectedMaterial(
                diffuseTexture: "ice_d.dds", noiseTexture: nil, direction: SIMD3(0, 0, 1),
                maxAngle: 60, falloffScale: 0.35, falloffBias: 0.4, noiseUVScale: 48,
                materialUVScale: 256, singlePassColor: SIMD3(1, 1, 1), singlePass: false
            )
        )
        surface.overlay = Material(
            diffuseTexture: "ice_d.dds", normalTexture: "ice_n.dds", uvOffset: .zero,
            uvScale: SIMD2(1, 1), alpha: 1, glossiness: 20, specularColor: SIMD3(0, 0, 1),
            specularStrength: 2, doubleSided: true, alphaBlend: false, alphaTestThreshold: nil,
            shading: shading
        )
        return surface
    }()

    @Test func theOverlayIsASecondPassWithTheSavedLook() throws {
        let result = Self.surface.applied(to: Self.model([Self.material("rock")], slots: [0, 0]))
        #expect(result.meshes.map(\.materialSlot) == [0, 0, 1, 1])
        #expect(result.meshes.map(\.name) == ["Shape0", "Shape0", "Shape0", "Shape0"])
        #expect(result.materials.count == 2)
        #expect(result.materials.first == Self.material("rock"), "the shape keeps its own look")
        let overlay = try #require(result.materials.last)
        #expect(overlay.diffuseTexture == "ice_d.dds")
        #expect(overlay.normalTexture == "rock_n.dds")
        #expect(overlay.uvScale == SIMD2(2, 2))
        #expect(overlay.glossiness == 20)
        #expect(overlay.doubleSided)
        #expect(overlay.shading.terms == [.emissive, .glowMap, .modelSpaceNormals])
        #expect(overlay.shading.glowTexture == "ice_g.dds")
        #expect(overlay.shading.projected == Self.surface.projected)
        #expect(overlay.drawState.decal && !overlay.drawState.castsShadows)
    }

    @Test func blendedAlphaTestedAndDecalShapesTakeNoOverlay() {
        var decal = MaterialDrawState.standard
        decal.decal = true
        let model = Self.model([
            Self.material("glass", blend: true), Self.material("leaf", cutoff: 0.5),
            Self.material("dirt", drawState: decal), .waterSurface
        ], slots: [0, 1, 2, 3])
        let result = Self.surface.applied(to: model)
        #expect(result.meshes.map(\.materialSlot) == [0, 1, 2, 3])
        #expect(result.materials == model.materials)
    }

    @Test func theOverlayStaysThroughTheCopiesAndKeysTheMesh() {
        var bare = Self.surface
        bare.overlay = nil
        #expect(Self.surface.cacheKey != bare.cacheKey)
        #expect(Self.surface.withAlphaCutoff(51).overlay == Self.surface.overlay)
        let skinned = ModelSurfaceOverride.skinned(Self.surface, skinTone: .one)
        #expect(skinned?.overlay == Self.surface.overlay)
    }
}
