// Scene-owned interaction metadata built from synthetic REFR/model-base
// records. No game data is embedded in these fixtures.

import Foundation
import OpenSkyCells
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

extension CellSceneBuilderTests {
    @Test(.enabled(if: Self.hasDevice))
    func resolvesInteractionNamesActionsAndOverride() throws {
        let cases: [(String, InteractionAction)] = [
            ("ACTI", .activate),
            ("CONT", .search),
            ("TREE", .harvest),
            ("FURN", .use),
            ("DOOR", .open),
            ("FLOR", .harvest),
            ("TACT", .talk)
        ]
        let voiceTypeField = ESMFixture.field("VNAM", Data([0xD5, 0x3A, 0x01, 0x00]))
        var refs = Data()
        var records: [String: Data] = [:]
        for (index, entry) in cases.enumerated() {
            let base = UInt32(0x300 + index)
            refs += refrRecord(formID: base + 0x100, base: base)
            records[entry.0, default: Data()] += modelBaseRecord(
                type: entry.0,
                formID: base,
                modelPath: nil,
                displayName: "\(entry.0) Name",
                activateTextOverride: entry.0 == "ACTI" ? "Mine" : nil,
                extraFields: entry.0 == "TACT" ? voiceTypeField : Data()
            )
        }
        let scene = try build(pluginData: plugin(
            temporaryRefs: refs,
            modelBaseRecords: records
        ))

        #expect(scene.interactions.count == cases.count)
        for (index, entry) in cases.enumerated() {
            let interaction = scene.interactions[FormID(UInt32(0x400 + index))]
            #expect(interaction?.name == "\(entry.0) Name")
            #expect(interaction?.action == entry.1)
        }
        #expect(scene.interactions[FormID(0x400)]?.actionLabel == "Mine")
        #expect(scene.interactions[FormID(0x404)]?.actionLabel == "Open")
        #expect(scene.interactions[FormID(0x405)]?.actionLabel == "Harvest")
        #expect(scene.interactions[FormID(0x406)]?.voiceType == FormID(0x0001_3AD5))
        #expect(scene.interactions[FormID(0x404)]?.voiceType == nil)
    }

    /// Each mesh marker is a seat in world space, with the record's keyword and disabled
    /// entries for its index. `MNAM` 0b10 turns marker 0 off. The root drops to the floor,
    /// and every seat carries the record's perch, activation, sandbox, and spell flags.
    @Test(.enabled(if: Self.hasDevice))
    func furnitureSeatsTakeMarkersAndKeywords() throws {
        try writeLooseFile("meshes/furniture/block.nif", Self.furnitureNIF)
        var disabledEntries = Data()
        disabledEntries.appendUInt16(0)
        disabledEntries.appendUInt16(2)
        var flags = Data()
        flags.appendUInt16(0x02)
        let keyword = ESMFixture.field("MNAM", ESMFixture.u32(0x0600_0002))
            + ESMFixture.field("FNAM", flags)
            + ESMFixture.field("NAM1", ESMFixture.u32(0x777))
            + ESMFixture.field("ENAM", ESMFixture.u32(0))
            + ESMFixture.field("NAM0", disabledEntries)
            + ESMFixture.field("ENAM", ESMFixture.u32(1))
            + ESMFixture.field("FNMK", ESMFixture.u32(0x900))
        let scene = try build(pluginData: plugin(
            temporaryRefs: refrRecord(
                formID: 0x400, base: 0x300, position: [100, 0, 0], rotation: [0, 0, .pi / 2]
            ),
            modelBaseRecords: ["FURN": modelBaseRecord(
                type: "FURN", formID: 0x300, modelPath: "furniture\\block.nif",
                displayName: "Block", extraFields: keyword
            )]
        ))
        let seats = try #require(scene.interactions[FormID(0x400)]?.seats)
        #expect(seats.count == 2)
        #expect(seats[0].keyword == nil)
        #expect(seats[1].keyword == FormID(0x900))
        // A z turn of a quarter maps model +x onto world -y, as the cell build places meshes.
        #expect(simd_distance(seats[1].position, [100, -10, 34]) < 0.01)
        #expect(simd_distance(seats[1].root, [100, -10, 0]) < 0.01)
        #expect(abs(seats[1].heading - (.pi / 2 + 1)) < 0.0001)
        #expect(seats[1].entryPoints == 2)
        #expect(seats[0].entryPoints == 0)
        #expect(!seats[0].isEnabled)
        #expect(seats[1].isEnabled)
        var rules = FurnitureRules(
            isPerch: true, ignoredBySandbox: true, associatedSpell: FormID(0x777)
        )
        rules.disablesActivation = true
        #expect(seats[0].rules == rules)
    }

    /// An automatic door is marked as one; a parent-only reference stays a target, flagged
    /// so the gate refuses it.
    @Test(.enabled(if: Self.hasDevice))
    func automaticDoorsAreMarkedAndParentOnlyReferencesTheirFlag() throws {
        var bounds = Data()
        for value: Int16 in [-10, -20, 0, 10, 20, 100] {
            bounds.appendUInt16(UInt16(bitPattern: value))
        }
        let door = ESMFixture.field("OBND", bounds) + ESMFixture.field("FNAM", Data([0x02]))
        let parentOnly = ESMFixture.field("XAPD", Data([0x01]))
        let scene = try build(pluginData: plugin(
            temporaryRefs: refrRecord(
                formID: 0x400, base: 0x300, position: [100, 0, 0], rotation: [0, 0, .pi / 2]
            ) + refrRecord(formID: 0x401, base: 0x301, extraFields: parentOnly) + refrRecord(
                formID: 0x402, base: 0x302, position: [26000, -6000, 0],
                teleport: TeleportFixture(door: 0x403, position: .zero, rotation: .zero)
            ),
            modelBaseRecords: [
                "DOOR": modelBaseRecord(
                    type: "DOOR", formID: 0x300, modelPath: nil, displayName: "Auto",
                    extraFields: door
                ) + modelBaseRecord(
                    type: "DOOR", formID: 0x302, modelPath: nil, displayName: "Load"
                ),
                "ACTI": modelBaseRecord(
                    type: "ACTI", formID: 0x301, modelPath: nil, displayName: "Hidden"
                )
            ]
        ))
        let built = try #require(scene.interactions[FormID(0x400)])
        #expect(built.isAutomaticDoor)
        #expect(!built.isInaccessibleDoor && !built.isLoadDoor)
        #expect(scene.interactions[FormID(0x402)]?.isLoadDoor == true)
        #expect(scene.interactions[FormID(0x401)]?.parentActivateOnly == true)
        #expect(scene.interactions[FormID(0x401)]?.isUnnamed == false)
    }

    /// The actor uses the allowed side that faces it most; up only when no side is allowed.
    @Test func aSeatEntryIsTheAllowedSideFacingTheActor() {
        let seat = FurnitureSeat(
            position: .zero, heading: 0, animationType: 1, keyword: nil, entryPoints: 0b0110
        )
        #expect(seat.entry(from: [5, 0, 0]) == 4)
        #expect(seat.entry(from: [0, -5, 0]) == 2)
        #expect(seat.entry(from: [0, 5, 0]) == 4)
        let lift = FurnitureSeat(
            position: .zero, heading: 0, animationType: 1, keyword: nil, entryPoints: 16
        )
        #expect(lift.entry(from: [5, 0, 0]) == 16)
    }

    /// A seat facing +y stands its user up in front for entry 1 and to the right for 4.
    @Test func aStandingActorStepsOutOnItsEntrySide() {
        let seat = FurnitureSeat(
            position: [10, 20, 39], heading: 0, animationType: 1, keyword: nil,
            entryPoints: 0b0101, root: [10, 20, 5]
        )
        let distance = FurnitureSeat.standDistance
        #expect(simd_distance(seat.standPoint(entry: 1), [10, 20 + distance, 5]) < 0.001)
        #expect(simd_distance(seat.standPoint(entry: 4), [10 + distance, 20, 5]) < 0.001)
        #expect(seat.standPoint(entry: 16) == seat.root)
        #expect(abs(seat.facingYaw - .pi / 2) < 0.0001)
    }

    private static var furnitureNIF: Data {
        var block = Data()
        block.appendUInt32(0)
        block.appendUInt32(2)
        for (x, heading) in [(Float(0), Float(0)), (10, 1)] {
            block.appendFloat32(x)
            block.appendFloat32(0)
            block.appendFloat32(34)
            block.appendFloat32(heading)
            block.appendUInt16(1)
            block.appendUInt16(2)
        }
        return NIFFixture.file(
            blocks: [.init("BSFurnitureMarkerNode", block)], strings: ["FRN"]
        )
    }
}
