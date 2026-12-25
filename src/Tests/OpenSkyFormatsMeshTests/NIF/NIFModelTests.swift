// Scene-graph flatten tests: transform accumulation down the parent chain,
// material slot dedup, skip rules, cycle/ref defense. Synthetic in-code
// files only (NIFFixture); docs/skyrim/formats/nif.md "Scene graph -> engine mesh".

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFModelTests {
    private func shape(
        prefix: Data = NIFFixture.avObjectPrefix(),
        skinRef: Int32 = -1,
        shaderPropertyRef: Int32 = -1,
        alphaPropertyRef: Int32 = -1,
        vertexCount: Int = 3
    ) -> Data {
        NIFFixture.staticTriangleShape(
            prefix: prefix,
            skinRef: skinRef,
            shaderPropertyRef: shaderPropertyRef,
            alphaPropertyRef: alphaPropertyRef,
            vertexCount: vertexCount
        )
    }

    @Test func accumulatesTransformsDownTheParentChain() throws {
        // BSFadeNode -> NiNode(translate) -> NiNode(rotate Z) -> BSTriShape(scale):
        // mesh transform must equal the ordered product of the three locals.
        let theta = MatrixMath.radians(fromDegrees: 90)
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSFadeNode", NIFFixture.niNode(children: [1])),
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(translation: SIMD3(0, 0, 100)),
                children: [2]
            )),
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(rotationRows: [
                    cosf(theta), -sinf(theta), 0,
                    sinf(theta), cosf(theta), 0,
                    0, 0, 1
                ]),
                children: [3]
            )),
            .init("BSTriShape", shape(
                prefix: NIFFixture.avObjectPrefix(scale: 2), shaderPropertyRef: 4
            )),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]))
        let model = try file.model()
        #expect(model.meshes.count == 1)
        let expected = MatrixMath.translation(SIMD3(0, 0, 100))
            * MatrixMath.rotationZ(radians: theta)
            * MatrixMath.scale(uniform: 2)
        let got = model.meshes[0].transform
        for column in 0 ..< 4 {
            #expect(simd_length(got[column] - expected[column]) < 1e-5)
        }
        #expect(model.meshes[0].positions.count == 3)
        #expect(model.skippedShapeCount == 0)
    }

    @Test func dropsEditorMarkerShapesAndSubtrees() throws {
        // Root -> [kept shape, "EditorMarker" shape, "editormarker" node -> shape].
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [
                .init("BSFadeNode", NIFFixture.niNode(children: [1, 2, 3])),
                .init("BSTriShape", shape(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 0), shaderPropertyRef: 5
                )),
                .init("BSTriShape", shape(prefix: NIFFixture.avObjectPrefix(nameIndex: 1))),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 2), children: [4]
                )),
                .init("BSTriShape", shape()),
                .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
            ],
            strings: ["CounterTop", "EditorMarker", "editormarker"]
        ))
        let model = try file.model()
        #expect(model.meshes.map(\.name) == ["CounterTop"])
        #expect(model.editorMarkerShapeCount == 2)
        #expect(model.skippedShapeCount == 0)
    }

    @Test func dedupsMaterialSlotsAcrossShapes() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2, 3])),
            .init("BSTriShape", shape(shaderPropertyRef: 4, alphaPropertyRef: 5)),
            .init("BSTriShape", shape(shaderPropertyRef: 4, alphaPropertyRef: 5)),
            .init("BSTriShape", shape(shaderPropertyRef: 6)),
            .init(
                "BSLightingShaderProperty",
                NIFFixture.bsLightingShaderProperty(glossiness: 32)
            ),
            .init("NiAlphaProperty", NIFFixture.niAlphaProperty(flags: 4844, threshold: 128)),
            .init(
                "BSLightingShaderProperty",
                NIFFixture.bsLightingShaderProperty(glossiness: 64)
            )
        ]))
        let model = try file.model()
        #expect(model.meshes.count == 3)
        #expect(model.materials.count == 2)
        #expect(model.meshes[0].materialSlot == model.meshes[1].materialSlot)
        #expect(model.meshes[2].materialSlot != model.meshes[0].materialSlot)
        #expect(model.materials[model.meshes[0].materialSlot].glossiness == 32)
        #expect(model.materials[model.meshes[2].materialSlot].glossiness == 64)
    }

    @Test func resolvesMaterialFromPropertyBlocks() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSTriShape", shape(shaderPropertyRef: 1, alphaPropertyRef: 3)),
            .init(
                "BSLightingShaderProperty",
                NIFFixture.bsLightingShaderProperty(
                    shaderFlags2: 0x8031, // double-sided bit set
                    uvScale: SIMD2(2, 2),
                    textureSetRef: 2,
                    alpha: 0.5,
                    glossiness: 100,
                    specularStrength: 3
                )
            ),
            .init("BSShaderTextureSet", NIFFixture.bsShaderTextureSet(paths: [
                "Textures\\Plants\\Leaf01.dds", "plants\\leaf01_n.dds"
            ])),
            .init(
                "NiAlphaProperty",
                NIFFixture.niAlphaProperty(flags: 0x200 | 4 << 10, threshold: 64)
            )
        ]))
        let model = try file.model()
        #expect(model.materials.count == 1)
        let material = model.materials[0]
        #expect(material.diffuseTexture == "textures/plants/leaf01.dds")
        #expect(material.normalTexture == "textures/plants/leaf01_n.dds")
        #expect(material.uvScale == SIMD2(2, 2))
        #expect(material.alpha == 0.5)
        #expect(material.glossiness == 100)
        #expect(material.specularStrength == 3)
        #expect(material.doubleSided)
        #expect(!material.alphaBlend)
        let threshold = try #require(material.alphaTestThreshold)
        #expect(abs(threshold - 64.0 / 255) < 1e-6)
    }

    @Test(arguments: [
        TintCase(
            shaderType: 4,
            tintTexture: "textures/actors/character/facegendata/facetint/skyrim.esm/0002bf9f.dds",
            tintsSkin: false, flags1: 0x8240_0701
        ),
        TintCase(shaderType: 5, tintTexture: nil, tintsSkin: true),
        TintCase(shaderType: 5, tintTexture: nil, tintsSkin: false, flags1: 0x8240_0301),
        TintCase(shaderType: 4, tintTexture: nil, tintsSkin: true, flags1: 0x8260_0701),
        TintCase(shaderType: 0, tintTexture: nil, tintsSkin: false, flags1: 0x8240_0301)
    ])
    func readsTheFaceTintAndSkinTintFromTheShaderFlags(_ tint: TintCase) throws {
        let slots = ["head.dds", "head_msn.dds", "head_sk.dds", "detail.dds", "", "", "", ""]
        var paths = slots
        paths[6] = "Actors\\Character\\FaceGenData\\FaceTint\\Skyrim.esm\\0002BF9F.dds"
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSTriShape", shape(shaderPropertyRef: 1)),
            .init(
                "BSLightingShaderProperty",
                NIFFixture.bsLightingShaderProperty(
                    shaderType: tint.shaderType, shaderFlags1: tint.flags1, textureSetRef: 2
                )
            ),
            .init("BSShaderTextureSet", NIFFixture.bsShaderTextureSet(paths: paths))
        ]))
        let material = try #require(file.model().materials.first)
        #expect(material.tintTexture == tint.tintTexture)
        #expect(material.tintsSkin == tint.tintsSkin)
    }

    @Test func undecodableEffectShaderFallsBack() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSTriShape", shape(shaderPropertyRef: 1)),
            .init("BSEffectShaderProperty", Data(count: 32))
        ]))
        let model = try file.model()
        #expect(model.materials == [.fallback])
    }

    @Test func outOfRangeShaderRefIsMalformed() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSTriShape", shape(shaderPropertyRef: 9))
        ]))
        #expect(throws: NIFError.self) {
            try file.model()
        }
    }

    @Test func rejectsSkinnedShapeWithMissingInstance() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2])),
            .init("BSTriShape", shape(skinRef: 3, shaderPropertyRef: 2)),
            .init("BSTriShape", shape())
        ]))
        #expect(throws: NIFError.malformed("block ref 3 out of range (3 blocks)")) {
            try file.model()
        }
    }

    @Test func ignoresNonDrawableLeavesAndSelectorNodes() throws {
        // Collision object and a selector node under the root: neither may
        // contribute meshes; the walk must not decode their payloads.
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2, 3])),
            .init("bhkCollisionObject", Data(count: 12)),
            .init("NiLODNode", NIFFixture.niNode(children: [3])),
            .init("BSTriShape", shape(shaderPropertyRef: 4)),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]))
        let model = try file.model()
        #expect(model.meshes.count == 1)
        #expect(model.skippedShapeCount == 0)
    }

    @Test func outOfRangeChildRefIsMalformed() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [9]))
        ]))
        #expect(throws: NIFError.malformed("block ref 9 out of range (1 blocks)")) {
            try file.model()
        }
    }

    @Test func refCycleIsMalformed() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("NiNode", NIFFixture.niNode(children: [0]))
        ]))
        #expect(throws: NIFError.self) {
            try file.model()
        }
    }

    @Test func absurdDepthIsMalformed() throws {
        // 70-node parent chain: deeper than any real asset, must throw
        // instead of recursing without bound.
        let blocks = (0 ..< 70).map { index in
            NIFFixture.Block("NiNode", NIFFixture.niNode(
                children: index < 69 ? [Int32(index + 1)] : []
            ))
        }
        let file = try NIFFile(data: NIFFixture.file(blocks: blocks))
        #expect(throws: NIFError.malformed("scene graph deeper than 64")) {
            try file.model()
        }
    }

    @Test func chainAtDepthCapFlattensOnASmallStack() throws {
        // A chain at the depth cap must flatten on a 64 KB stack, well under
        // the 512 KB of a secondary thread. A recursive walk would overflow it.
        let depthCap = 64
        let blocks = (0 ... depthCap).map { index in
            NIFFixture.Block("NiNode", NIFFixture.niNode(
                children: index < depthCap ? [Int32(index + 1)] : []
            ))
        }
        let data = NIFFixture.file(blocks: blocks)
        let meshCount = try onSmallStack {
            try? NIFFile(data: data).model().meshes.count
        }
        #expect(meshCount == 0)
    }

    @Test func negativeRootsAndEmptyFilesYieldEmptyModels() throws {
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [.init("NiNode", NIFFixture.niNode())],
            roots: [-1]
        ))
        let model = try file.model()
        #expect(model.meshes.isEmpty)
        #expect(model.materials.isEmpty)
    }
}

extension NIFModelTests {
    struct TintCase: Sendable {
        let shaderType: UInt32
        let tintTexture: String?
        let tintsSkin: Bool
        /// SLSF1 bit 21 is FaceGen_RGB_Tint, and bit 10 Facegen_Detail_Map.
        var flags1: UInt32 = 0x8260_0301
    }
}

/// Runs `work` on a thread with a deliberately small stack and hands back its
/// result, so a test can show that a parser walk does not spend one call frame
/// per graph level.
nonisolated private func onSmallStack<T: Sendable>(
    _ work: @escaping @Sendable () -> T
) throws -> T {
    let result = SmallStackResult<T>()
    let finished = DispatchSemaphore(value: 0)
    let thread = Thread {
        result.value = work()
        finished.signal()
    }
    thread.stackSize = 64 * 1024
    thread.start()
    finished.wait()
    return try #require(result.value)
}

/// Hand-off slot for `onSmallStack`. The semaphore orders the single write
/// before the single read; the compiler cannot see that, hence `@unchecked`.
nonisolated private final class SmallStackResult<T: Sendable>: @unchecked Sendable {
    var value: T?
}

extension NIFModelTests {
    @Test func shapeWithoutShaderPropertyIsNotDrawn() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2])),
            .init("BSTriShape", shape(alphaPropertyRef: 3)),
            .init("BSTriShape", shape(shaderPropertyRef: 4)),
            .init("NiAlphaProperty", NIFFixture.niAlphaProperty(flags: 4844, threshold: 128)),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]))
        let model = try file.model()
        #expect(model.meshes.count == 1)
        #expect(model.skippedShapeCount == 1)
    }
}
