// Lighting decoder tests use synthetic in-code records only. Layouts:
// UESP CELL/LGTM/LIGH pages + xEdit dev-4.1.6 wbDefinitionsTES5.pas.

import Foundation
@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import Testing

struct LightingRecordDecoderTests {
    @Test func lightingTemplateUsesDALCDirectionalAmbient() throws {
        var dalc = Data()
        appendColor(101, 102, 103, to: &dalc)
        appendColor(104, 105, 106, to: &dalc)
        appendColor(107, 108, 109, to: &dalc)
        appendColor(110, 111, 112, to: &dalc)
        appendColor(113, 114, 115, to: &dalc)
        appendColor(116, 117, 118, to: &dalc)
        appendColor(0, 0, 0, to: &dalc) // unused specular color
        dalc.appendFloat32(1) // unused Fresnel power
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("InteriorTemplate"))
            + ESMFixture.field("DATA", ESMFixture.cellLightingData(inherits: 0))
            + ESMFixture.field("DALC", dalc)
        let template = try LightingTemplate(
            record: ESMFixture.parseRecord(ESMFixture.record("LGTM", formID: 0x6175D, data: fields))
        )

        #expect(template.editorID == "InteriorTemplate")
        #expect(template.values.directionalAmbient?.positiveX == color(101, 102, 103))
        #expect(template.values.directionalAmbient?.negativeZ == color(116, 117, 118))
    }

    @Test func resolverAppliesInheritancePerField() throws {
        let local = try #require(try CellLightingValues.decode(
            ESMFixture.cellLightingData(inherits: 0x0001 | 0x0010 | 0x0100),
            hasInheritFlags: true
        ))
        var templateData = ESMFixture.cellLightingData(inherits: 0)
        templateData.replaceSubrange(0 ..< 4, with: [200, 201, 202, 0])
        templateData.replaceSubrange(16 ..< 20, with: floatBytes(1600))
        templateData.replaceSubrange(36 ..< 40, with: floatBytes(3))
        let template = try #require(try CellLightingValues.decode(
            templateData,
            hasInheritFlags: false
        ))

        let resolved = try #require(CellSceneBuilder.CellInteriorLighting.resolvedLighting(
            cell: local,
            template: template
        ))
        #expect(resolved.ambientColor == color(200, 201, 202))
        #expect(resolved.directionalColor == local.directionalColor)
        #expect(resolved.fogFar == 1600)
        #expect(resolved.fogPower == 3)
        #expect(resolved.inherits.isEmpty)
    }

    /// Fog distances of 0 take the game's clamp: far 163,840 and near 17 % of it.
    @Test func aCellWithoutFogDistancesFogsAtTheFarthest() throws {
        var data = ESMFixture.cellLightingData(inherits: 0)
        data.replaceSubrange(12 ..< 20, with: floatBytes(0) + floatBytes(0))
        let values = try #require(try CellLightingValues.decode(data, hasInheritFlags: true))
        let lighting = try #require(CellSceneBuilder.CellInteriorLighting.renderLighting(
            cell: values,
            template: nil
        ))
        #expect(lighting.fog?.farDistance == 163_840)
        #expect(lighting.fog?.nearDistance == 163_840 * 0.17)
        #expect(lighting.ambientColor == color(10, 20, 30))
        #expect(CellSceneBuilder.CellInteriorLighting
            .renderLighting(cell: nil, template: nil) == nil)
    }

    @Test func lightDecodesExactDATAAndFNAM() throws {
        var data = Data()
        data.appendUInt32(UInt32(bitPattern: -1))
        data.appendUInt32(512)
        appendColor(128, 64, 32, to: &data)
        data.appendUInt32(LightRecord.Flags([.inverseSquare, .pulse]).rawValue)
        data.appendFloat32(2)
        data.appendFloat32(60) // FOV
        data.appendFloat32(5) // near clip
        for value: Float in [0.75, 0.3, 4] {
            data.appendFloat32(value)
        }
        data.appendUInt32(4) // value
        data.appendFloat32(1.5) // weight
        var fnam = Data()
        fnam.appendFloat32(0.5)
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("WarmLight"))
            + ESMFixture.field("DATA", data)
            + ESMFixture.field("FNAM", fnam)
        let light = try LightRecord(
            record: ESMFixture.parseRecord(ESMFixture.record("LIGH", formID: 0x1234, data: fields))
        )

        #expect(light.editorID == "WarmLight")
        #expect(light.time == -1)
        #expect(light.radius == 512)
        #expect(light.color == color(128, 64, 32))
        #expect(light.flags == [.inverseSquare, .pulse])
        #expect(light.flicker == LightRecord.FlickerEffect(
            period: 0.75, intensityAmplitude: 0.3, movementAmplitude: 4
        ))
        let animation = try #require(RenderLightAnimation(light: light, reference: 7))
        #expect(animation.kind == .pulse)
        #expect(animation.period == 0.75)
        #expect(light.falloffExponent == 2)
        #expect(light.fieldOfView == 60)
        #expect(light.nearClip == 5)
        #expect(light.fade == 0.5)
        #expect(light.itemValue == ItemValue(value: 4, weight: 1.5))
        #expect(light.shinesWhenPlaced)
        #expect(light.addedColor == light.color)
    }

    @Test func aPlacedLightAddsItsFadeOffsetAndKeepsItsDepthBias() throws {
        var data = Data()
        data.appendUInt32(UInt32(bitPattern: -1))
        data.appendUInt32(256)
        appendColor(255, 255, 255, to: &data)
        data.appendUInt32(0)
        data.appendFloat32(1)
        data.append(Data(count: 28))
        var fnam = Data()
        fnam.appendFloat32(1.25)
        let fields = ESMFixture.field("DATA", data) + ESMFixture.field("FNAM", fnam)
        let light = try LightRecord(record: ESMFixture.parseRecord(ESMFixture.record(
            "LIGH", formID: 0x10, data: fields
        )))
        typealias Lighting = CellSceneBuilder.CellInteriorLighting
        #expect(Lighting.fade(of: light, offset: nil) == 1.25)
        #expect(Lighting.fade(of: light, offset: 0.5) == 1.75)
        #expect(Lighting.fade(of: light, offset: -2) == 0)
        #expect(Lighting.shadowDepthBias(nil) == 1)
        #expect(Lighting.shadowDepthBias(0) == 1)
        #expect(Lighting.shadowDepthBias(2.5) == 2.5)
    }

    /// A shadow spotlight faces the reference's +X and takes its `XLIG` FOV offset; an offset
    /// that reaches 180 degrees turns it into a hemisphere.
    @Test func aShadowSpotlightTakesItsConeFromTheRecordAndTheReference() throws {
        var data = Data()
        data.appendUInt32(0)
        data.appendUInt32(300)
        appendColor(255, 255, 255, to: &data)
        data.appendUInt32(LightRecord.Flags.shadowSpotlight.rawValue)
        data.appendFloat32(0)
        data.appendFloat32(100) // FOV
        data.appendFloat32(4) // near clip
        data.append(Data(count: 20))
        let light = try LightRecord(record: ESMFixture.parseRecord(ESMFixture.record(
            "LIGH", formID: 0x20, data: ESMFixture.field("DATA", data)
        )))
        typealias Lighting = CellSceneBuilder.CellInteriorLighting
        let shape = Lighting.shadowShape(of: light, fieldOfViewOffset: 20, rotation: .zero)
        guard case let .spot(spot) = shape else {
            Issue.record("expected a spot, got \(shape)")
            return
        }
        #expect(abs(spot.halfAngle - 60 * .pi / 180) < 1e-5)
        #expect(spot.nearClip == 4)
        #expect(spot.edgeExponent == 1)
        #expect(spot.forward == SIMD3(1, 0, 0))
        let wide = Lighting.shadowShape(of: light, fieldOfViewOffset: 80, rotation: .zero)
        #expect(wide == .hemisphere(.world))
    }

    /// Only a light that is off by default makes no light where it is placed.
    @Test func lightRejectsWrongDATASizeAndReadsItsKind() throws {
        let bad = ESMFixture.field("DATA", Data(count: 47))
        #expect(throws: (any Error).self) {
            _ = try LightRecord(record: ESMFixture.parseRecord(ESMFixture.record(
                "LIGH",
                data: bad
            )))
        }

        for flags: LightRecord.Flags in [
            .negative, .spotLight, .shadowSpotlight, .offByDefault
        ] {
            var data = Data(count: 48)
            data[8] = 255
            data.replaceSubrange(12 ..< 16, with: uint32Bytes(flags.rawValue))
            let light = try LightRecord(
                record: ESMFixture.parseRecord(ESMFixture.record(
                    "LIGH", data: ESMFixture.field("DATA", data)
                ))
            )
            #expect(light.shinesWhenPlaced == (flags != .offByDefault))
            #expect(light.addedColor.x == (flags == .negative ? -1 : 1))
        }
    }

    @Test func referenceDecodesLightOverrides() throws {
        var name = Data()
        name.appendUInt32(0x100)
        var radius = Data()
        radius.appendFloat32(384)
        var emittance = Data()
        emittance.appendUInt32(0x200)
        let fields = ESMFixture.field("NAME", name)
            + ESMFixture.field("DATA", Data(count: 24))
            + ESMFixture.field("XRDS", radius)
            + ESMFixture.field("XEMI", emittance)
        let reference = try PlacedReference(
            record: ESMFixture.parseRecord(ESMFixture.record("REFR", data: fields))
        )

        #expect(reference.lightRadius == 384)
        #expect(reference.emittance == FormID(0x200))
    }

    @Test func nearestPointLightsAreStableAndBounded() {
        let lights = (0 ..< 10).map { index in
            RenderPointLight(
                position: SIMD3(Float(9 - index), 0, 0),
                radius: 100,
                color: .one,
                falloffExponent: 1
            )
        }
        let scene = RenderScene(instances: [], pointLights: lights)
        let nearest = scene.nearestPointLights(to: .zero, limit: 8)

        #expect(nearest.count == 8)
        #expect(nearest.map(\.position.x) == [0, 1, 2, 3, 4, 5, 6, 7])
    }

    private func appendColor(
        _ red: UInt8,
        _ green: UInt8,
        _ blue: UInt8,
        to data: inout Data
    ) {
        data.append(contentsOf: [red, green, blue, 0])
    }

    private func color(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> SIMD3<Float> {
        SIMD3(Float(red) / 255, Float(green) / 255, Float(blue) / 255)
    }

    private func floatBytes(_ value: Float) -> Data {
        uint32Bytes(value.bitPattern)
    }

    private func uint32Bytes(_ value: UInt32) -> Data {
        var data = Data()
        data.appendUInt32(value)
        return data
    }
}
