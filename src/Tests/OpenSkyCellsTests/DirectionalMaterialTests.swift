// A MATO record turned into the directional material a static's shapes take.

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyWorldTesting
import Testing

struct DirectionalMaterialTests {
    /// A 52-byte `DATA`: falloff scale and bias, noise and material UV scale, projection
    /// vector, normal dampener, single-pass colour, single-pass flag, snow flag.
    private static func properties(singlePass: Bool) throws -> MaterialObject.Properties {
        var data = ESMFixture.f32([0.35, 0.4, 48, 256, 0, 0, -1, 0.75, 0.5, 0.5, 0.5])
        data.appendUInt32(singlePass ? 1 : 0)
        data.appendUInt32(1)
        let record = try ESMFixture.record("MATO", fields: [("DATA", data)])
        return try #require(MaterialObject(record: record).properties)
    }

    @Test func anOverlayLiesAgainstItsProjectionVector() throws {
        let overlay = try CellSceneBuilder.CellObjectBuilder.projectedMaterial(
            Self.properties(singlePass: false), maxAngle: 60, overlayTexture: "moss.dds"
        )
        #expect(overlay.direction == SIMD3(0, 0, 1))
        #expect(overlay.diffuseTexture == "moss.dds")
        #expect(overlay.normalDampener == 0.75)
        #expect(overlay.isSnow)
        #expect(!overlay.singlePass)
    }

    @Test func aSinglePassMaterialUsesTheSharedMapsStraightDown() throws {
        let layer = try CellSceneBuilder.CellObjectBuilder.projectedMaterial(
            Self.properties(singlePass: true), maxAngle: 60, overlayTexture: nil
        )
        #expect(layer.direction == SIMD3(0, 0, 1))
        #expect(layer.diffuseTexture == "textures\\effects\\projecteddiffuse.dds")
        #expect(layer.singlePass)
    }

    private static func object(
        singlePass: Bool, saved: [Data]
    ) throws -> MaterialObject {
        var data = ESMFixture.f32([0.35, 0.4, 48, 256, 0, 0, -1, 0.75, 0.5, 0.5, 0.5])
        data.appendUInt32(singlePass ? 1 : 0)
        data.appendUInt32(1)
        return try MaterialObject(record: ESMFixture.record(
            "MATO", fields: saved.map { ("DNAM", $0) } + [("DATA", data)]
        ))
    }

    /// The overlay's look is its saved lighting property; without one the static is bare.
    @Test func anOverlayTakesItsLookFromItsSavedProperty() throws {
        let saved = NIFFixture.file(blocks: [
            .init(
                "BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty(textureSetRef: 1)
            ),
            .init("BSShaderTextureSet", NIFFixture.bsShaderTextureSet(paths: ["textures\\ice.dds"]))
        ])
        typealias Builder = CellSceneBuilder.CellObjectBuilder
        let look = try Builder.directionalLook(
            Self.object(singlePass: false, saved: [saved]), maxAngle: 60
        )
        #expect(look?.projected.diffuseTexture == "textures/ice.dds")
        #expect(look?.overlay?.diffuseTexture == "textures/ice.dds")
        #expect(try Builder.directionalLook(
            Self.object(singlePass: false, saved: []), maxAngle: 60
        ) == nil)
        let single = try Builder.directionalLook(
            Self.object(singlePass: true, saved: [saved]), maxAngle: 60
        )
        #expect(single?.projected.diffuseTexture == Builder.projectedDiffusePath)
        #expect(single?.overlay == nil)
    }

    /// The second read of a material comes from the cache; a missing record has no look.
    @Test(.enabled(if: CellSceneFixture.hasDevice))
    func aBaseFindsItsMaterialInTheLoadOrder() throws {
        let fixture = try CellSceneFixture()
        var data = ESMFixture.f32([0.35, 0.4, 48, 256, 0, 0, -1, 0.75, 0.5, 0.5, 0.5])
        data.appendUInt32(1)
        data.appendUInt32(1)
        let record = ESMFixture.record(
            "MATO", formID: 0x500, data: ESMFixture.field("DATA", data)
        )
        let objects = try fixture.makeBuilder(
            pluginData: fixture.plugin(modelBaseRecords: ["MATO": record]),
            device: #require(CellSceneFixture.device)
        ).objectBuilder
        func look(_ material: FormID?) -> DirectionalLook? {
            objects.directionalLook(for: StaticObject.DirectionalMaterial(
                maxAngle: 60, material: material, consideredSnow: false
            ))
        }
        let first = look(FormID(0x500))
        #expect(first?.projected.singlePass == true)
        #expect(look(FormID(0x500)) == first)
        #expect(look(FormID(0x501)) == nil)
        #expect(look(nil) == nil)
    }
}
