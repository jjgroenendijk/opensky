// Scene-graph flatten of selector nodes and effect shapes. Synthetic in-code
// files only (NIFFixture); docs/skyrim/formats/nif.md.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFModelSwitchAndEffectTests {
    private func shape(shaderPropertyRef: Int32 = -1, alphaPropertyRef: Int32 = -1) -> Data {
        NIFFixture.staticTriangleShape(
            shaderPropertyRef: shaderPropertyRef,
            alphaPropertyRef: alphaPropertyRef
        )
    }

    @Test func switchNodeDrawsOnlyItsActiveChild() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("NiSwitchNode", NIFFixture.niSwitchNode(children: [2, 3], activeIndex: 1)),
            .init("BSTriShape", shape(shaderPropertyRef: 6)),
            .init("NiNode", NIFFixture.niNode(children: [4, 5])),
            .init("BSTriShape", shape(shaderPropertyRef: 6)),
            .init("BSTriShape", shape(shaderPropertyRef: 6)),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]))
        #expect(try file.model().meshes.count == 2)
    }

    @Test func switchNodeIndexPastItsChildrenDrawsNothing() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiSwitchNode", NIFFixture.niSwitchNode(children: [1], activeIndex: 4)),
            .init("BSTriShape", shape())
        ]))
        #expect(try file.model().meshes.isEmpty)
    }

    /// The stage nodes are hidden in the file, as the game's barricades are.
    @Test func aDamageStageDrawsOnlyTheStageNodesThatHoldIt() throws {
        func stage(_ child: Int32, from low: UInt8, to high: UInt8) -> Data {
            var data = NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(flags: 0xF), children: [child]
            )
            data.append(contentsOf: [low, high, 0])
            return data
        }
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2])),
            .init("BSDamageStage", stage(3, from: 0, to: 1)),
            .init("BSDamageStage", stage(4, from: 2, to: 2)),
            .init("BSTriShape", shape(shaderPropertyRef: 5)),
            .init("BSTriShape", shape(shaderPropertyRef: 5)),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]))
        #expect(try file.model().meshes.count == 1, "no stage set is stage 0")
        #expect(try file.model(damageStage: 1).meshes.count == 1)
        #expect(try file.model(damageStage: 2).meshes.count == 1)
        #expect(try file.model(damageStage: 3).meshes.isEmpty)
    }

    /// A hidden blast node and one below a switch count; a damage stage node is none.
    @Test func blastNodesKeepTheirStagesAndTheirPlace() throws {
        func range(_ low: UInt8, _ high: UInt8, atZ height: Float, children: [Int32]) -> Data {
            var data = NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(
                    flags: 0xF, translation: SIMD3(0, 0, height)
                ),
                children: children
            )
            data.append(contentsOf: [low, high, 0])
            return data
        }
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiSwitchNode", NIFFixture.niSwitchNode(children: [1, 2], activeIndex: 0)),
            .init("BSDamageStage", range(0, 1, atZ: 5, children: [])),
            .init("BSBlastNode", range(1, 2, atZ: 10, children: [3])),
            .init("BSBlastNode", range(3, 3, atZ: 1, children: []))
        ]))
        let nodes = try file.blastSites().nodes
        #expect(nodes.map(\.minimumStage) == [1, 3])
        #expect(nodes.map(\.maximumStage) == [2, 3])
        #expect(nodes.map(\.transform.columns.3.z) == [10, 11])
    }

    /// Two shapes at x 0 and x 30, each with radius 10; the one with radius 0 is left out.
    @Test func theModelsSphereHoldsTheSpheresOfItsShapes() throws {
        func shape(atX place: Float, radius: Float) -> Data {
            NIFFixture.bsTriShape(
                center: SIMD3(place, 0, 0), radius: radius, attributes: 0, strideDwords: 0
            )
        }
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(), children: [1, 2, 3, 0]
            )),
            .init("BSTriShape", shape(atX: 0, radius: 10)),
            .init("BSTriShape", shape(atX: 30, radius: 10)),
            .init("BSTriShape", shape(atX: 900, radius: 0))
        ]))
        let bound = try file.blastSites().bound
        #expect(bound == BoundingSphere(center: SIMD3(15, 0, 0), radius: 25))
    }

    @Test func waterShaderShapeGetsTheWaterSurfaceMaterial() throws {
        // The block body is not decoded: the cell's WATR gives the look.
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("BSTriShape", shape(shaderPropertyRef: 2)),
            .init("BSWaterShaderProperty", Data(count: 16))
        ]))
        let model = try file.model()
        #expect(model.meshes.count == 1)
        #expect(model.materials[0] == .waterSurface)
        #expect(model.materials[0].waterSurface)
    }

    @Test func effectShapeDrawsItsSourceTextureBlendedOrAdded() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2, 3])),
            .init("BSTriShape", shape(shaderPropertyRef: 4, alphaPropertyRef: 6)),
            .init("BSTriShape", shape(shaderPropertyRef: 5)),
            .init("BSTriShape", shape(shaderPropertyRef: 4, alphaPropertyRef: 7)),
            .init("BSEffectShaderProperty", NIFParticleFixture.effectShaderProperty(
                flags2: 0x10,
                sourceTexture: "textures\\effects\\cloudtile.dds"
            )),
            .init("BSEffectShaderProperty", NIFParticleFixture.effectShaderProperty()),
            // SRC_ALPHA / INV_SRC_ALPHA, then SRC_ALPHA / ONE (additive).
            .init("NiAlphaProperty", NIFFixture.niAlphaProperty(flags: 0xED, threshold: 0)),
            .init("NiAlphaProperty", NIFFixture.niAlphaProperty(flags: 0x0D, threshold: 0))
        ]))
        let model = try file.model()
        #expect(model.meshes.count == 3, "the untextured shape draws too")
        #expect(model.skippedShapeCount == 0)
        #expect(model.materials.contains { $0.diffuseTexture == nil && $0.effect != nil })
        let blends = model.meshes.map { model.materials[$0.materialSlot].additiveBlend }
        #expect(Set(blends) == [nil, .sourceAlpha])
        let material = try #require(model.materials.first {
            $0.additiveBlend == nil && $0.diffuseTexture != nil
        })
        #expect(material.diffuseTexture == "textures/effects/cloudtile.dds")
        #expect(material.alphaBlend)
        #expect(material.doubleSided)
    }

    /// Particle emitter source meshes set the hidden bit; the game never draws them.
    @Test func hiddenShapesAndHiddenNodesDoNotDraw() throws {
        let hidden = NIFFixture.avObjectPrefix(flags: 0xF)
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2, 3])),
            .init("BSTriShape", shape(shaderPropertyRef: 5)),
            .init(
                "BSTriShape",
                NIFFixture.staticTriangleShape(prefix: hidden, shaderPropertyRef: 5)
            ),
            .init("NiNode", NIFFixture.niNode(prefix: hidden, children: [4])),
            .init("BSTriShape", shape(shaderPropertyRef: 5)),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]))
        let model = try file.model()
        #expect(model.meshes.count == 1)
        #expect(model.skippedShapeCount == 1)
    }

    @Test func effectShapeCarriesItsUnlitShading() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSTriShape", shape(shaderPropertyRef: 1, alphaPropertyRef: 2)),
            // Flags 1: vertex alpha, palette color and alpha, falloff.
            // Flags 2: vertex colors.
            .init("BSEffectShaderProperty", NIFParticleFixture.effectShaderProperty(
                flags1: 0x78,
                flags2: 0x20,
                sourceTexture: "textures\\effects\\fxwhitewater01.dds",
                baseColor: SIMD4(0.5, 0.25, 1, 0.75),
                baseColorScale: 2,
                falloff: SIMD4(0.9, 0.1, 1, 0.2),
                greyscaleTexture: "textures\\effects\\gradients\\gradwhitewater.dds"
            )),
            .init("NiAlphaProperty", NIFFixture.niAlphaProperty(flags: 0xED, threshold: 0))
        ]))
        let effect = try #require(try file.model().materials.first?.effect)
        #expect(effect.baseColor == SIMD4(0.5, 0.25, 1, 0.75))
        #expect(effect.baseColorScale == 2)
        #expect(effect.paletteTexture == "textures/effects/gradients/gradwhitewater.dds")
        #expect(effect.paletteColor && effect.paletteAlpha)
        #expect(effect.falloff == SIMD4(0.9, 0.1, 1, 0.2))
        #expect(effect.vertexColors && effect.vertexAlpha)
        #expect(effect.softFalloffDepth == nil)
        #expect(effect.lightingInfluence == nil)
        #expect(!effect.externalEmittance && !effect.weaponBlood)
    }

    /// The flags of a vanilla weapon's blood edge (`BloodEdge01.dds`): weapon blood only.
    @Test func weaponBloodShapeCarriesItsFlag() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSTriShape", shape(shaderPropertyRef: 1)),
            .init("BSEffectShaderProperty", NIFParticleFixture.effectShaderProperty(
                flags1: 0x8C00_0000, flags2: 0x20000,
                sourceTexture: "textures\\blood\\bloodedge01.dds"
            ))
        ]))
        let effect = try #require(try file.model().materials.first?.effect)
        #expect(effect.weaponBlood)
    }

    /// The flags of the heat-haze dome over `fireplacewood01burning.nif`. Its slot 0
    /// texture is the normal map that bends the scene.
    @Test func aRefractionShapeDrawsThroughItsNormalMap() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSTriShape", shape(shaderPropertyRef: 1)),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty(
                shaderFlags1: 0x8241_8309, textureSetRef: 2, refractionStrength: 0.4
            )),
            .init("BSShaderTextureSet", NIFFixture.bsShaderTextureSet(paths: [
                "effects/vaportilenormal_n.dds", "", "", "", "", "", "", ""
            ]))
        ]))
        let model = try file.model()
        let material = try #require(model.materials.first)
        #expect(model.skippedShapeCount == 0)
        #expect(material.diffuseTexture == nil)
        #expect(material.normalTexture == "textures/effects/vaportilenormal_n.dds")
        #expect(material.shading.terms.isSuperset(of: [.refraction, .fireRefraction]))
        #expect(material.shading.refractionStrength == 0.4)
        #expect(!material.drawState.castsShadows)
    }

    /// Tree branches carry wind weight in vertex alpha; it must not cut them away.
    @Test func treeAnimatedShapeKeepsVertexAlphaAsWindWeight() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2])),
            .init("BSTriShape", Self.colouredShape(shaderPropertyRef: 3, alpha: 51)),
            .init("BSTriShape", Self.colouredShape(shaderPropertyRef: 4, alpha: 51)),
            .init(
                "BSLightingShaderProperty",
                NIFFixture.bsLightingShaderProperty(
                    shaderFlags1: 0x8040_0308, shaderFlags2: 0x2200_8031
                )
            ),
            .init(
                "BSLightingShaderProperty",
                NIFFixture.bsLightingShaderProperty(shaderFlags1: 0x8040_0308)
            )
        ]))
        let model = try file.model()
        let meshes = model.meshes
        #expect(meshes.count == 2)
        #expect(meshes.allSatisfy { mesh in mesh.colors.allSatisfy { abs($0.w - 0.2) < 0.01 } })
        #expect(model.materials[meshes[0].materialSlot].drawState.windWeighted)
        #expect(!model.materials[meshes[1].materialSlot].drawState.windWeighted)
    }

    @Test func litShapeHasNoEffectShading() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSTriShape", shape())
        ]))
        #expect(try file.model().materials.first?.effect == nil)
    }
}

extension NIFModelSwitchAndEffectTests {
    /// The static triangle with an RGBA vertex colour after the tangent.
    static func colouredShape(shaderPropertyRef: Int32, alpha: UInt8, rgb: UInt8 = 255) -> Data {
        var record = Data()
        record.appendFloat32(1)
        record.appendFloat32(2)
        record.appendFloat32(3)
        record.appendFloat32(0)
        record.appendFloat16(0)
        record.appendFloat16(0)
        record.append(contentsOf: [128, 128, 255, 128])
        record.append(contentsOf: [255, 128, 128, 128])
        record.append(contentsOf: [rgb, rgb, rgb, alpha])
        return NIFFixture.bsTriShape(
            shaderPropertyRef: shaderPropertyRef,
            attributes: 0x3B,
            strideDwords: 8,
            vertexRecords: Array(repeating: record, count: 3),
            triangles: [0, 1, 2]
        )
    }
}

extension NIFModelSwitchAndEffectTests {
    /// The blend modes of the alpha flags, and what the game draws an effect shape with.
    @Test(arguments: [
        (SIMD2(0, 0), .sourceAlpha), (SIMD2(6, 9), .sourceAlpha), (SIMD2(6, 0), .sourceAlpha),
        (SIMD2(6, 7), nil), (SIMD2(4, 7), nil)
    ] as [(SIMD2<UInt16>, AdditiveBlend?)])
    func anEffectShapeAddsOnlyWithTheGamesPairs(
        modes: SIMD2<UInt16>, blend: AdditiveBlend?
    ) throws {
        let material = try effectMaterial(alphaFlags: 1 | modes.x << 1 | modes.y << 5)
        #expect(material.alphaBlend)
        #expect(material.additiveBlend == blend)
        #expect(material.effect?.addsWithPlainFog == (modes == SIMD2(6, 9)))
    }

    @Test(arguments: [
        (SIMD2(4, 1), .destinationColour), (SIMD2(1, 2), .sourceColour),
        (SIMD2(4, 7), .keepingFrame), (SIMD2(6, 7), nil), (SIMD2(0, 0), nil)
    ] as [(SIMD2<UInt16>, MultiplyBlend?)])
    func anEffectShapeMultipliesTheFrame(modes: SIMD2<UInt16>, blend: MultiplyBlend?) throws {
        let material = try effectMaterial(alphaFlags: 1 | modes.x << 1 | modes.y << 5)
        #expect(material.effect?.multiplyBlend == blend)
    }

    @Test func aTotalAlphaBelowOneBlendsWithBlendingOff() throws {
        #expect(try effectMaterial(alphaFlags: 0, alpha: 0.5).alphaBlend)
        #expect(try !effectMaterial(alphaFlags: 0).alphaBlend)
    }

    private func effectMaterial(alphaFlags: UInt16, alpha: Float = 1) throws -> Material {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSTriShape", shape(shaderPropertyRef: 1, alphaPropertyRef: 2)),
            .init("BSEffectShaderProperty", NIFParticleFixture.effectShaderProperty(
                sourceTexture: "textures\\effects\\shade.dds",
                baseColor: SIMD4(1, 1, 1, alpha)
            )),
            .init("NiAlphaProperty", NIFFixture.niAlphaProperty(flags: alphaFlags, threshold: 0))
        ]))
        return try #require(try file.model().materials.first)
    }
}
