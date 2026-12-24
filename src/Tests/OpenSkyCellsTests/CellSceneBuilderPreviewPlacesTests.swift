// The preview of a light, an actor, and a mesh that fails, and where the preview puts
// the camera: the cell that holds a reference, the floor of an interior, and the eye of
// a player who arrives through a door. Synthetic plugin only.

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyTagsTesting
import OpenSkyTerrain
import OpenSkyWorldTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct CellSceneBuilderPreviewPlacesTests: CellSceneBuilderFixture {
    let dataURL: URL
    private let spot = PlacedReference.Placement(position: SIMD3(10, 20, 30), rotation: .zero)
    private let room: UInt32 = 0x5000
    private let emptyRoom: UInt32 = 0x5001

    init() throws {
        dataURL = try Self.makeDataDirectory()
    }

    /// A lamp, with the wall as its model unless `model` names another: 48 bytes of DATA.
    private func lightRecord(
        formID: UInt32, radius: UInt32 = 256, flags: UInt32 = 0, model: String = "arch\\wall.nif"
    ) -> Data {
        var data = Data()
        data.appendUInt32(UInt32(bitPattern: -1))
        data.appendUInt32(radius)
        data.append(contentsOf: [255, 200, 100, 0])
        data.appendUInt32(flags)
        data.appendFloat32(1)
        data.append(Data(count: 8))
        data.append(Data(count: 12))
        data.appendUInt32(0)
        data.appendFloat32(0)
        var fnam = Data()
        fnam.appendFloat32(1)
        return ESMFixture.record("LIGH", formID: formID, data: ESMFixture.field(
            "MODL", ESMFixture.zstring(model)
        ) + ESMFixture.field("DATA", data) + ESMFixture.field("FNAM", fnam))
    }

    private func makeBuilder() throws -> CellSceneBuilder {
        try writeLooseFile("meshes/arch/wall.nif", unitNIF())
        try writeLooseFile("meshes/torso_m.nif", unitNIF())
        try writeLooseFile("meshes/lamp.nif", NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("NiNode", NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(
                nameIndex: 0, translation: SIMD3(0, 8, 0)
            )))
        ], strings: ["AttachLight"]))
        let door = refrRecord(
            formID: 0x201, base: 0x100, position: SIMD3(-5, -5, 0),
            teleport: TeleportFixture(
                door: 0x300, position: SIMD3(1, 2, 3), rotation: SIMD3(0, 0, 0.5)
            )
        )
        var records = actorChainRecords(npc: 0x800)
        records["LIGH"] = lightRecord(formID: 0x700)
            + lightRecord(formID: 0x701, radius: 0, flags: 0x4)
            + lightRecord(formID: 0x702, flags: 0x20)
            + lightRecord(formID: 0x703, flags: 0x408, model: "lamp.nif")
        let device = try #require(Self.device)
        return try makeBuilder(
            pluginData: plugin(
                temporaryRefs: refrRecord(formID: 0x200, base: 0x100, position: SIMD3(5, 5, 0))
                    + door,
                statRecords: statRecord(formID: 0x100, modelPath: "arch\\wall.nif")
                    + statRecord(formID: 0x102, modelPath: "arch\\missing.nif"),
                modelBaseRecords: records,
                interiorRecords: interiorCellGroup(
                    formID: room,
                    refs: refrRecord(formID: 0x300, base: 0x100, position: SIMD3(0, 0, 100))
                ) + interiorCellGroup(formID: emptyRoom, refs: Data())
            ),
            device: device
        )
    }

    @Test func anActorIsFramedAsAStandingBox() {
        let tall = ModelBounds(min: SIMD3(-10, -10, 0), max: SIMD3(10, 10, 500))
        let box = CellSceneBuilder.CellPreviewBuilder.standingBox(tall, feet: .zero)
        #expect(box.min == SIMD3(-45, -45, 0))
        #expect(box.max == SIMD3(45, 45, 160))
        let short = ModelBounds(min: .zero, max: SIMD3(1, 1, 20))
        #expect(CellSceneBuilder.CellPreviewBuilder.standingBox(short, feet: .zero).max.z == 64)
    }

    @Test func aFramingBoxReplacesThePlacementsBounds() {
        var subject = PreviewSubject()
        #expect(subject.bounds == nil)
        let framing = ModelBounds(min: .zero, max: SIMD3(1, 2, 3))
        subject.framing = framing
        #expect(subject.bounds == framing)
    }

    @Test(.enabled(if: Self.hasDevice)) func aLightDrawsItsModelAndItsLight() throws {
        let preview = try makeBuilder().previewBuilder
        let subject = try #require(preview.previewObject(base: FormID(0x700), placement: spot))
        #expect(subject.placements.count == 1)
        #expect(subject.pointLights.count == 1)
        #expect(subject.pointLights.first?.position == spot.position)
        #expect(subject.pointLights.first?.radius == 256)
    }

    /// The rotation and the scale of the reference move the light, and turn its flicker.
    @Test(.enabled(if: Self.hasDevice)) func aLightShinesFromItsModelsLightNode() throws {
        let preview = try makeBuilder().previewBuilder
        let turned = PlacedReference.Placement(
            position: spot.position, rotation: SIMD3(0, 0, .pi)
        )
        let subject = try #require(
            preview.previewObject(base: FormID(0x703), placement: turned, scale: 2)
        )
        let light = try #require(subject.pointLights.first)
        #expect(simd_distance(light.position, SIMD3(10, 4, 30)) < 1e-4)
        #expect(light.radius == 256)
        let axis = try #require(light.animation?.placement.columns.1)
        #expect(simd_distance(axis, SIMD4(0, -2, 0, 0)) < 1e-4)
        guard case let .spot(cone) = light.shadowShape else {
            Issue.record("expected a spot, got \(light.shadowShape)")
            return
        }
        #expect(simd_distance(cone.forward, SIMD3(-1, 0, 0)) < 1e-4)
    }

    /// `XEMI` gives a mesh its glow and no light, and does not replace the light of a lamp.
    @Test(.enabled(if: Self.hasDevice)) func anEmittanceLightMakesNoPointLight() throws {
        func placed(base: UInt32) throws -> PlacedReference {
            var name = Data()
            name.appendUInt32(base)
            var emittance = Data()
            emittance.appendUInt32(0x701)
            return try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
                "REFR", formID: 0x210, data: ESMFixture.field("NAME", name)
                    + ESMFixture.field("DATA", Data(count: 24))
                    + ESMFixture.field("XEMI", emittance)
            )))
        }
        let lights = try makeBuilder().interiorLighting.resolvePointLights([
            placed(base: 0x100), placed(base: 0x700)
        ])
        #expect(lights.map(\.radius) == [256])
        #expect(lights.first?.emittanceRegion == nil)
    }

    /// A negative light takes its colour away, and a radius of 0 becomes 0.1. A light that is
    /// off by default makes no light.
    @Test(.enabled(if: Self.hasDevice)) func aPlacedLightFollowsItsKind() throws {
        let preview = try makeBuilder().previewBuilder
        let negative = try #require(preview.previewObject(base: FormID(0x701), placement: spot))
        #expect(negative.pointLights.first?.color.x == -1)
        #expect(negative.pointLights.first?.radius == 0.1)
        let off = try #require(preview.previewObject(base: FormID(0x702), placement: spot))
        #expect(off.pointLights.isEmpty)
    }

    @Test(.enabled(if: Self.hasDevice)) func aMissingMeshIsAFailure() throws {
        let preview = try makeBuilder().previewBuilder
        let subject = try #require(preview.previewObject(base: FormID(0x102), placement: spot))
        #expect(subject.placements.isEmpty)
        #expect(subject.modelPath == "arch\\missing.nif")
        #expect(subject.failures.contains { $0.hasPrefix("mesh arch\\missing.nif") })
    }

    @Test(.enabled(if: Self.hasDevice)) func anActorStandsOnItsFeet() throws {
        let preview = try makeBuilder().previewBuilder
        let subject = preview.previewActor(base: FormID(0x800), placement: spot)
        #expect(subject.placements.count == 1)
        let framing = try #require(subject.framing)
        #expect(framing.min.z == spot.position.z)
        #expect(framing.max.z >= spot.position.z + 64)
    }

    @Test(.enabled(if: Self.hasDevice)) func theCellOfAReferenceIsFoundInsideOrOutside() throws {
        let preview = try makeBuilder().previewPlaces
        #expect(preview.previewCell(holding: FormID(0x200)) == .exterior(
            cell: FormID(0x2B), worldspace: "Tamriel", grid: CellCoordinate(x: 0, y: 0)
        ))
        #expect(preview.previewCell(holding: FormID(0x300)) == .interior(
            cell: FormID(room), entryDoor: nil
        ))
        #expect(preview.previewCell(holding: FormID(0x999)) == nil)
    }

    @Test(.enabled(if: Self.hasDevice)) func aDoorGivesTheEyeOfAnArrivingPlayer() throws {
        let preview = try makeBuilder().previewPlaces
        let eye = try #require(preview.previewEntryEye(door: FormID(0x201)))
        #expect(eye.position.x == 1)
        #expect(eye.position.y == 2)
        #expect(eye.position.z > 3)
        #expect(eye.rotation == SIMD3(0, 0, 0.5))
        #expect(preview.previewEntryEye(door: FormID(0x200)) == nil)
    }

    @Test(.enabled(if: Self.hasDevice)) func anInteriorSpotStandsInTheMiddleOfTheRoom() throws {
        let builder = try makeBuilder()
        let scene = try builder.interiorBuilder.buildInteriorScene(cellFormID: FormID(room))
        let bounds = try #require(scene.bounds)
        let placement = builder.previewPlaces.previewSpot(in: scene)
        let middle = (bounds.min + bounds.max) * 0.5
        #expect(placement.position.x == middle.x)
        #expect(placement.position.y == middle.y)
        #expect(placement.position.z == bounds.min.z)

        let empty = try builder.interiorBuilder.buildInteriorScene(cellFormID: FormID(emptyRoom))
        #expect(builder.previewPlaces.previewSpot(in: empty).position == .zero)
    }
}
