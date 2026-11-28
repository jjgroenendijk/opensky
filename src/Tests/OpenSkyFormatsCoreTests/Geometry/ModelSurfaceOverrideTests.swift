// A head part's texture set and tint, and a base record's per-shape texture
// sets, laid over a synthetic model.

import Foundation
@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct ModelSurfaceOverrideTests {
    private static func model(colors: [SIMD4<Float>]) -> Model {
        let mesh = Mesh(
            name: "Hair", transform: matrix_identity_float4x4,
            positions: [.zero, SIMD3(1, 0, 0)], normals: [], tangents: [], bitangents: [],
            uvs: [], colors: colors, indices: [0, 1, 0], materialSlot: 0
        )
        let material = Material(
            diffuseTexture: "textures/old_d.dds", normalTexture: "textures/old_n.dds",
            uvOffset: .zero, uvScale: SIMD2(1, 1), alpha: 1, glossiness: 80,
            specularColor: SIMD3(1, 1, 1), specularStrength: 1, doubleSided: false,
            alphaBlend: false, alphaTestThreshold: 0.5
        )
        return Model(meshes: [mesh], materials: [material], skippedShapeCount: 0)
    }

    @Test func replacesTexturesAndMultipliesTheTintIntoVertexColors() {
        let surface = ModelSurfaceOverride(
            diffuseTexture: "textures/new_d.dds", normalTexture: nil, tint: SIMD3(0.5, 1, 0)
        )
        let result = surface.applied(to: Self.model(colors: [
            SIMD4(1, 1, 1, 1),
            SIMD4(0.5, 0.5, 0.5, 0.2)
        ]))
        #expect(result.materials.first?.diffuseTexture == "textures/new_d.dds")
        #expect(result.materials.first?.normalTexture == "textures/old_n.dds")
        #expect(result.materials.first?.alphaTestThreshold == 0.5)
        #expect(result.meshes.first?.colors == [SIMD4(0.5, 1, 0, 1), SIMD4(0.25, 0.5, 0, 0.2)])
    }

    @Test func aPlacedAlphaCutoffReplacesOnlyAFlaggedThreshold() {
        let plain = ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        let surface = plain.withAlphaCutoff(51)
        #expect(surface.cacheKey != plain.cacheKey)
        #expect(!surface.isEmpty)
        #expect(plain.withAlphaCutoff(nil) == plain)
        #expect(surface.applied(to: Self.model(colors: [])).materials.first?
            .alphaTestThreshold == 0.5)
        var model = Self.model(colors: [])
        let base = model.materials[0]
        var state = MaterialDrawState()
        state.takesPlacedAlphaCutoff = true
        model = Model(
            meshes: model.meshes,
            materials: [Material(
                diffuseTexture: base.diffuseTexture, normalTexture: base.normalTexture,
                uvOffset: .zero, uvScale: SIMD2(1, 1), alpha: 1, glossiness: 80,
                specularColor: SIMD3(1, 1, 1), specularStrength: 1, doubleSided: false,
                alphaBlend: false, alphaTestThreshold: 0.5, drawState: state
            )],
            skippedShapeCount: 0
        )
        #expect(surface.applied(to: model).materials.first?.alphaTestThreshold == 0.2)
    }

    @Test func aFaceTintKeepsTheDiffuseAndSetsTheTintTexture() {
        let surface = ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil,
            faceTintTexture: "textures/opensky/facetint/a.dds"
        )
        let result = surface.applied(to: Self.model(colors: []))
        #expect(result.materials.first?.diffuseTexture == "textures/old_d.dds")
        #expect(result.materials.first?.tintTexture == "textures/opensky/facetint/a.dds")
        #expect(!surface.isEmpty)
        let plain = ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        #expect(surface.cacheKey != plain.cacheKey)
    }

    @Test func aMeshWithoutColorsTakesTheTintAndAnEmptyOverrideKeysAlike() {
        let surface = ModelSurfaceOverride(
            diffuseTexture: nil,
            normalTexture: nil,
            tint: SIMD3(1, 0, 0)
        )
        let result = surface.applied(to: Self.model(colors: []))
        #expect(result.meshes.first?.colors == [SIMD4(1, 0, 0, 1), SIMD4(1, 0, 0, 1)])
        let empty = ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        #expect(empty.isEmpty)
        #expect(surface.cacheKey != empty.cacheKey)
    }

    @Test func aShapeSwapRetexturesOnlyThatShape() {
        let base = Self.model(colors: [])
        let other = base.meshes[0]
        let rock = Mesh(
            name: "Rock", transform: other.transform, positions: other.positions,
            normals: [], tangents: [], bitangents: [], uvs: [], colors: [],
            indices: other.indices, materialSlot: 0
        )
        let model = Model(meshes: [other, rock], materials: base.materials, skippedShapeCount: 0)
        let surface = ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil,
            shapes: [ModelSurfaceOverride.ShapeTextures(
                shapeName: "rock", diffuseTexture: "textures/grass_d.dds", normalTexture: nil
            )]
        )
        let result = surface.applied(to: model)
        #expect(result.meshes.map(\.materialSlot) == [0, 1])
        #expect(result.materials.map(\.diffuseTexture) == [
            "textures/old_d.dds", "textures/grass_d.dds"
        ])
        #expect(result.materials.last?.normalTexture == "textures/old_n.dds")
        #expect(!surface.isEmpty)
        let plain = ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        #expect(surface.cacheKey != plain.cacheKey)
    }

    @Test func theSkinToneTintsOnlySkinTintShapes() {
        let base = Self.model(colors: [])
        var shading = SurfaceShading()
        shading.terms = [.softLighting]
        shading.tintColor = SIMD3(1, 1, 1)
        let skin = Material(
            diffuseTexture: "textures/body.dds", normalTexture: nil, uvOffset: .zero,
            uvScale: SIMD2(1, 1), alpha: 1, glossiness: 80, specularColor: SIMD3(1, 1, 1),
            specularStrength: 1, doubleSided: false, alphaBlend: false,
            alphaTestThreshold: nil, tintsSkin: true, shading: shading
        )
        let hand = Mesh(
            name: "Hands", transform: base.meshes[0].transform,
            positions: base.meshes[0].positions, normals: [], tangents: [], bitangents: [],
            uvs: [], colors: [], indices: [0, 1, 0], materialSlot: 1
        )
        let model = Model(
            meshes: [base.meshes[0], hand], materials: base.materials + [skin],
            skippedShapeCount: 0
        )
        let surface = ModelSurfaceOverride.skinned(nil, skinTone: SIMD3(1, 0.5, 0.25))
        let result = surface?.applied(to: model)
        #expect(result?.meshes.allSatisfy(\.colors.isEmpty) == true)
        #expect(result?.materials[0].shading.tintColor == nil)
        #expect(result?.materials[1].tintsSkin == true)
        // The actor's own colour replaces the NIF tint colour; the other terms stay.
        #expect(result?.materials[1].shading.tintColor == SIMD3(1, 0.5, 0.25))
        #expect(result?.materials[1].shading.terms == [.softLighting])
        #expect(surface?.cacheKey != ModelSurfaceOverride.skinned(nil, skinTone: .one)?.cacheKey)
        #expect(ModelSurfaceOverride.skinned(nil, skinTone: nil) == nil)
    }

    @Test func theHairColourTintsHairShapesAndASolidPartTurnsFaceGenToSkin() {
        let base = Self.model(colors: [])
        var hairShading = SurfaceShading()
        hairShading.tintColor = SIMD3(0.3, 0.3, 0.3)
        hairShading.terms = [.hairSoftLighting]
        let hair = Material(
            diffuseTexture: "textures/hair.dds", normalTexture: nil, uvOffset: .zero,
            uvScale: SIMD2(1, 1), alpha: 1, glossiness: 80, specularColor: SIMD3(1, 1, 1),
            specularStrength: 1, doubleSided: false, alphaBlend: false,
            alphaTestThreshold: nil, tintsHair: true, shading: hairShading
        )
        var faceShading = SurfaceShading()
        faceShading.terms = [.faceDetail, .hairSoftLighting, .softLighting]
        faceShading.detailTexture = "textures/detail.dds"
        let scar = Material(
            diffuseTexture: "textures/scar.dds", normalTexture: nil, uvOffset: .zero,
            uvScale: SIMD2(1, 1), alpha: 1, glossiness: 80, specularColor: SIMD3(1, 1, 1),
            specularStrength: 1, doubleSided: false, alphaBlend: false,
            alphaTestThreshold: nil, tintTexture: "textures/facetint.dds", isFaceGen: true,
            shading: faceShading
        )
        let model = Model(
            meshes: base.meshes, materials: base.materials + [hair, scar], skippedShapeCount: 0
        )
        var surface = ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil, skinTone: SIMD3(0.5, 0.4, 0.3)
        )
        surface.hairTint = SIMD3(1.004, 0.502, 0.251)
        let kept = surface.applied(to: model)
        #expect(kept.materials[0].shading.tintColor == nil)
        #expect(kept.materials[1].shading.tintColor == SIMD3(1.004, 0.502, 0.251))
        #expect(kept.materials[2].isFaceGen)
        #expect(kept.materials[2].tintTexture == "textures/facetint.dds")
        surface.solidTint = true
        let solid = surface.applied(to: model).materials[2]
        #expect(solid.tintsSkin)
        #expect(!solid.isFaceGen)
        #expect(solid.tintTexture == nil)
        #expect(solid.shading.detailTexture == nil)
        #expect(solid.shading.terms == [.softLighting])
        #expect(solid.shading.tintColor == SIMD3(0.5, 0.4, 0.3))
        #expect(!surface.isEmpty)
        let cut = surface.withAlphaCutoff(128)
        #expect(cut.solidTint && cut.hairTint == surface.hairTint)
        let skinned = ModelSurfaceOverride.skinned(surface, skinTone: .one)
        #expect(skinned?.solidTint == true)
        #expect(surface.cacheKey != ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil, skinTone: SIMD3(0.5, 0.4, 0.3)
        ).cacheKey)
    }

    @Test func theRaceSkinTexturesReplaceOnlySkinTintShapes() {
        let base = Self.model(colors: [])
        var shading = SurfaceShading()
        shading.terms = [.specular, .specularMap, .softLighting]
        shading.glowTexture = "textures/body_sk.dds"
        shading.backLightTexture = "textures/body_s.dds"
        let skin = Material(
            diffuseTexture: "textures/body.dds", normalTexture: "textures/body_msn.dds",
            uvOffset: .zero, uvScale: SIMD2(1, 1), alpha: 1, glossiness: 30,
            specularColor: SIMD3(1, 1, 1), specularStrength: 3, doubleSided: false,
            alphaBlend: false, alphaTestThreshold: nil, tintsSkin: true, shading: shading
        )
        let model = Model(
            meshes: base.meshes, materials: base.materials + [skin], skippedShapeCount: 0
        )
        let textures = ModelSurfaceOverride.SkinTextures(
            diffuse: "textures/lizard.dds", normal: "textures/lizard_msn.dds",
            lightMask: "textures/lizard_sk.dds", specular: "textures/lizard_s.dds"
        )
        let surface = ModelSurfaceOverride.skinned(
            ModelSurfaceOverride(
                diffuseTexture: nil, normalTexture: nil, tint: nil, skinTextures: textures
            ),
            skinTone: .one
        )
        let result = surface?.applied(to: model)
        #expect(result?.materials[0].diffuseTexture == "textures/old_d.dds")
        #expect(result?.materials[1].diffuseTexture == "textures/lizard.dds")
        #expect(result?.materials[1].normalTexture == "textures/lizard_msn.dds")
        #expect(result?.materials[1].shading.glowTexture == "textures/lizard_sk.dds")
        #expect(result?.materials[1].shading.backLightTexture == "textures/lizard_s.dds")
        let human = ModelSurfaceOverride.skinned(nil, skinTone: .one)
        #expect(surface?.cacheKey != human?.cacheKey, "the skin tone must not hide the set")
    }

    @Test func theNormalDampenerIsPartOfTheCacheKey() {
        func surface(dampener: Float) -> ModelSurfaceOverride {
            ModelSurfaceOverride(
                diffuseTexture: nil, normalTexture: nil, tint: nil, shapes: [],
                projected: ProjectedMaterial(
                    diffuseTexture: "moss.dds", noiseTexture: nil, direction: SIMD3(0, 0, 1),
                    maxAngle: 60, falloffScale: 0.35, falloffBias: 0.4, noiseUVScale: 48,
                    materialUVScale: 256, singlePassColor: SIMD3(1, 1, 1), singlePass: false,
                    normalDampener: dampener
                )
            )
        }
        #expect(surface(dampener: 0.75).cacheKey != surface(dampener: 1).cacheKey)
    }
}
