// The far-away model: `DNAM` 0x2C distance, `ANAM` armour, and when it shows.
// See docs/skyrim/formats/actors.md, the `NPC_` fields.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct FarAwayModelTests {
    private static func npc(
        _ formID: UInt32, distance: Float?, armor: UInt32? = nil, template: UInt32? = nil
    ) throws -> ActorBase {
        var acbs = Data()
        acbs.appendUInt32(0)
        for _ in 0 ..< 7 {
            acbs.appendUInt16(0)
        }
        acbs.appendUInt16(template == nil ? 0 : 0x0001)
        acbs.appendUInt16(0)
        acbs.appendUInt16(0)
        var fields = ESMFixture.field("ACBS", acbs)
        if let distance {
            var dnam = Data(count: 0x2C)
            dnam.appendFloat32(distance)
            dnam.append(Data(count: 4))
            fields += ESMFixture.field("DNAM", dnam)
        }
        for (type, value) in [("ANAM", armor), ("TPLT", template)] {
            guard let value else { continue }
            var data = Data()
            data.appendUInt32(value)
            fields += ESMFixture.field(type, data)
        }
        return try ActorBase(
            record: ESMFixture.parseRecord(ESMFixture.record("NPC_", formID: formID, data: fields)),
            localized: false
        )
    }

    @Test func theDistanceIsClampedAndKeptWhole() throws {
        #expect(try Self.npc(1, distance: 10000.7).stats.farAwayModelDistance == 10000)
        #expect(try Self.npc(2, distance: 90000).stats.farAwayModelDistance == 65535)
        #expect(try Self.npc(3, distance: -5).stats.farAwayModelDistance == 0)
        #expect(try Self.npc(4, distance: .nan).stats.farAwayModelDistance == 0)
        #expect(try Self.npc(5, distance: nil).stats.farAwayModelDistance == 0)
    }

    @Test func theModelShowsBeyondTheDistanceAndGoesWithinIt() throws {
        #expect(FarAwayModel(armor: FormID(0x10), distance: 0) == nil)
        #expect(FarAwayModel(armor: nil, distance: 100) == nil)
        let model = try #require(FarAwayModel(armor: FormID(0x10), distance: 100))
        #expect(model.change(cameraDistance: 150, carried: 0, worn: false) == .show)
        #expect(model.change(cameraDistance: 150, carried: 1, worn: false) == .show)
        #expect(model.change(cameraDistance: 150, carried: 1, worn: true) == nil)
        #expect(model.change(cameraDistance: 100, carried: 2, worn: true) == .hide)
        #expect(model.change(cameraDistance: 50, carried: 0, worn: false) == nil)
    }

    @Test func aTemplateGivesTheModelThroughItsTraits() throws {
        let template = try Self.npc(0x20, distance: 10000, armor: 0x30)
        let child = try Self.npc(0x21, distance: 0, template: 0x20)
        let resolver = ActorTemplateResolver(
            actors: [0x20: template, 0x21: child], leveledActors: [:]
        )
        let model = try resolver.resolveFarAwayModel(base: FormID(0x21))
        #expect(model == FarAwayModel(armor: FormID(0x30), distance: 10000))
    }
}
