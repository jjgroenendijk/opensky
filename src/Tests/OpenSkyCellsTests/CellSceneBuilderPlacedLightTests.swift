// A placed light draws its own model, and a light that is off keeps its stick
// (docs/skyrim/formats/lighting.md#the-model-of-a-placed-light). Synthetic plugin only.

import Foundation
import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyObjectAnimation
import OpenSkyPhysics
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct CellSceneBuilderPlacedLightTests: CellSceneBuilderFixture {
    let dataURL: URL
    /// A point of the built cell.
    private static let spot = SIMD3<Float>(24600, -8000, 30)

    init() throws {
        dataURL = try Self.makeDataDirectory()
        try writeLooseFile("meshes/torch.nif", torchNIF(bsxFlags: 0x10))
        try writeLooseFile("meshes/spark.nif", unitNIF())
        try writeLooseFile("meshes/solid.nif", collisionRenderNIF())
        try writeLooseFile("meshes/swing.nif", swingNIF())
    }

    @Test(.enabled(if: Self.hasDevice)) func aPlacedLightDrawsItsModelAtItsPlace() throws {
        let scene = try build(pluginData: lightPlugin())
        #expect(drawn(scene).count == 2)
        #expect(drawn(scene).allSatisfy {
            let place = $0.modelMatrix.columns.3
            return SIMD3(place.x, place.y, place.z) == Self.spot
        })
        #expect(scene.renderScene.pointLights.count == 1)
    }

    /// Without the add-on bit a placed model gives no add-on.
    @Test(.enabled(if: Self.hasDevice)) func aModelWithoutTheAddOnBitDrawsNoAddOn() throws {
        try writeLooseFile("meshes/torch.nif", torchNIF(bsxFlags: 0))
        let scene = try build(pluginData: lightPlugin() + sparkAddOn())
        #expect(drawn(scene).count == 2)
    }

    @Test(.enabled(if: Self.hasDevice)) func aPlacedLightDrawsItsModelInAnInterior() throws {
        let bytes = plugin(
            modelBaseRecords: ["LIGH": lightRecord()],
            interiorRecords: interiorCellGroup(
                formID: 0x5000, refs: refrRecord(formID: 0x200, base: 0x700)
            )
        )
        let builder = try makeBuilder(pluginData: bytes, device: #require(Self.device))
        let scene = try builder.interiorBuilder.buildInteriorScene(cellFormID: FormID(0x5000))
        #expect(drawn(scene).count == 2)
    }

    @Test(.enabled(if: Self.hasDevice)) func aLightWithoutAModelDrawsNothingAndShines() throws {
        let scene = try build(pluginData: lightPlugin(model: nil))
        #expect(drawn(scene).isEmpty)
        #expect(scene.renderScene.pointLights.count == 1)
        #expect(scene.summary.markerSkipCount == 1)
        #expect(scene.summary.referenceAccountingIsExact)
    }

    /// The record flag 0x020 takes only the light; the reference flag 0x80 also the flame.
    @Test(.enabled(if: Self.hasDevice), arguments: [
        (UInt32(0x20), UInt32(0), 2), (0, 0x80, 1)
    ])
    func aLightThatIsOffKeepsItsModel(
        recordFlags: UInt32, referenceFlags: UInt32, meshes: Int
    ) throws {
        let scene = try build(pluginData: lightPlugin(
            recordFlags: recordFlags, referenceFlags: referenceFlags
        ))
        #expect(drawn(scene).count == meshes)
        #expect(scene.renderScene.pointLights.isEmpty)
    }

    @Test(.enabled(if: Self.hasDevice), arguments: [(UInt32(0), 2, 1), (0x20, 1, 0)])
    func aLightMadeDuringPlayGoesByItsRecord(
        recordFlags: UInt32, meshes: Int, lights: Int
    ) throws {
        let scene = try build(
            pluginData: plugin(modelBaseRecords: ["LIGH": lightRecord(flags: recordFlags)]),
            state: spawnState(base: 0x700, position: Self.spot)
        )
        #expect(drawn(scene).count == meshes)
        #expect(scene.renderScene.pointLights.count == lights)
    }

    /// The add-on model is one mesh more. Without an `ADDN` for the node, water does nothing.
    @Test(.enabled(if: Self.hasDevice), arguments: [
        (Float(10), true, 3, 1), (50, true, 2, 0), (50, false, 2, 1)
    ])
    func waterPutsOutALightWithAFilledAddOnNode(
        waterHeight: Float, hasAddOn: Bool, meshes: Int, lights: Int
    ) throws {
        var bytes = lightPlugin(waterHeight: waterHeight)
        if hasAddOn {
            bytes += sparkAddOn()
        }
        let scene = try build(pluginData: bytes)
        #expect(drawn(scene).count == meshes)
        #expect(scene.renderScene.pointLights.count == lights)
    }

    /// Flag 0x002 makes it an item, and the distant flag of a reference does nothing here.
    @Test(.enabled(if: Self.hasDevice), arguments: [
        (UInt32(0), UInt32(0), ReferenceFadeCategory.object), (0x2, 0, .item),
        (0x2, 0x10000, .item), (0, 0x8000, .visibleWhenDistant)
    ])
    func theModelFadesAsAnItemWhenItCanBeCarried(
        recordFlags: UInt32, referenceFlags: UInt32, category: ReferenceFadeCategory
    ) throws {
        let scene = try build(pluginData: lightPlugin(
            recordFlags: recordFlags, referenceFlags: referenceFlags
        ))
        #expect(drawn(scene).map { $0.fadeCategory } == [category, category])
    }

    @Test(.enabled(if: Self.hasDevice)) func aBaseWithTheNeverFadeFlagStaysWhole() throws {
        let scene = try build(pluginData: plugin(
            temporaryRefs: refrRecord(formID: 0x200, base: 0x700, position: Self.spot),
            modelBaseRecords: ["LIGH": Self.flagged(lightRecord(), 0x40)]
        ))
        #expect(drawn(scene).map { $0.fadeCategory } == [.none, .none])
    }

    @Test(.enabled(if: Self.hasDevice)) func theModelCollides() throws {
        let scene = try build(pluginData: lightPlugin(model: "solid.nif"))
        #expect(scene.staticCollision.shapes.contains { $0.reference == FormID(0x200) })
    }

    /// The light hangs on the node its model animates; the light of a still model does not.
    @Test(.enabled(if: Self.hasDevice)) func aLightFollowsTheAnimatedNodeOfItsModel() throws {
        let still = try build(pluginData: lightPlugin())
        #expect(still.renderScene.pointLights.map(\.mount) == [nil])
        let scene = try build(pluginData: lightPlugin(model: "swing.nif"))
        let mesh = try #require(scene.nodeAnimations.first)
        #expect(mesh.reference == 0x200)
        let mount = try #require(mesh.lightMount)
        #expect(scene.renderScene.pointLights.map(\.mount) == [mount])
        mount.publish(MatrixMath.translation(Self.spot + SIMD3(0, 0, 40)))
        #expect(scene.renderScene.lights.followNodes())
        #expect(scene.renderScene.pointLights.first?.position == Self.spot + SIMD3(0, 0, 40))
    }

    // MARK: - Fixtures

    private func sparkAddOn() -> Data {
        ESMFixture.topGroup("ADDN", contents: ESMFixture.recordBytes(
            "ADDN", formID: 0x900, fields: [
                ("MODL", ESMFixture.zstring("spark.nif")), ("DATA", ESMFixture.u32(5)),
                ("DNAM", ESMFixture.u16(40, 0))
            ]
        ))
    }

    private func drawn(_ scene: CellScene) -> [DrawInstance] {
        (scene.renderScene.opaque + scene.renderScene.alphaTested).flatMap(\.instances)
    }

    private func lightPlugin(
        recordFlags: UInt32 = 0, referenceFlags: UInt32 = 0, model: String? = "torch.nif",
        waterHeight: Float? = nil
    ) -> Data {
        plugin(
            temporaryRefs: Self.flagged(
                refrRecord(formID: 0x200, base: 0x700, position: Self.spot), referenceFlags
            ),
            modelBaseRecords: ["LIGH": lightRecord(flags: recordFlags, model: model)],
            cellFlags: waterHeight == nil ? 0 : Cell.Flags.hasWater.rawValue,
            cellWaterHeightBits: waterHeight?.bitPattern
        )
    }

    /// The flags follow the type and the size in a record header.
    private static func flagged(_ record: Data, _ flags: UInt32) -> Data {
        var record = record
        var bytes = Data()
        bytes.appendUInt32(flags)
        record.replaceSubrange(8 ..< 12, with: bytes)
        return record
    }

    private func lightRecord(flags: UInt32 = 0, model: String? = "torch.nif") -> Data {
        var data = Data()
        data.appendUInt32(UInt32(bitPattern: -1))
        data.appendUInt32(256)
        data.append(contentsOf: [255, 200, 100, 0])
        data.appendUInt32(flags)
        data.appendFloat32(1)
        data.append(Data(count: 28))
        var fade = Data()
        fade.appendFloat32(1)
        let fields = model.map { ESMFixture.field("MODL", ESMFixture.zstring($0)) } ?? Data()
        return ESMFixture.record(
            "LIGH", formID: 0x700,
            data: fields + ESMFixture.field("DATA", data) + ESMFixture.field("FNAM", fade)
        )
    }

    /// A shape on the light's node, which a controller moves.
    private func swingNIF() -> Data {
        NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 0, controllerRef: 2), children: [5]
            )),
            .init("NiTransformController", NIFBlockFixture.transformController(
                flags: 0xC, interpolator: 3
            )),
            .init("NiTransformInterpolator", NIFFixture.transformInterpolator(data: 4)),
            .init("NiTransformData", NIFFixture.transformData(
                rotations: [], translations: [(0, .zero), (1, [10, 0, 0])]
            )),
            shapeBlock(),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ], strings: ["AttachLight"])
    }

    private func shapeBlock() -> NIFFixture.Block {
        NIFFixture.Block("BSTriShape", NIFFixture.bsTriShape(
            shaderPropertyRef: 6,
            attributes: Self.staticAttributes,
            strideDwords: Self.staticStrideDwords,
            vertexRecords: [SIMD3<Float>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 1)]
                .map(vertexRecord(position:)),
            triangles: [0, 1, 2]
        ))
    }

    /// A flame node, a stick node, and an add-on node with the index 5.
    private func torchNIF(bsxFlags: UInt32) -> Data {
        let shape = shapeBlock()
        return NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(extraDataRefs: [7]), children: [1, 2, 3]
            )),
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 0), children: [4]
            )),
            .init("NiNode", NIFFixture.niNode(children: [5])),
            .init("BSValueNode", NIFBlockFixture.valueNode(value: 5)),
            shape,
            shape,
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty()),
            .init("BSXFlags", NIFBlockFixture.extraData(NIFBlockFixture.uint32(bsxFlags)))
        ], strings: ["TorchFire"])
    }
}
