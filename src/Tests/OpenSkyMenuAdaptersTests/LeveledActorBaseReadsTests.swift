// The base of a leveled actor holds each field from the record its template flags name
// (docs/skyrim/actors/actor-resolution.md).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct LeveledActorBaseReadsTests {
    private typealias Fixture = ESMFixture
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x31)
    private static let placed = FormID(0x10)
    private static let picked = FormID(0x20)
    private static let useTraits: UInt16 = 0x0001

    private let host = MenuHost()

    private static func npc(
        _ form: FormID, name: String, female: Bool, template: UInt32?
    ) throws -> ActorBase {
        let stats = Fixture.u32(female ? 1 : 0) + Data(count: 14)
            + Fixture.u16(template == nil ? 0 : useTraits) + Data(count: 4)
        var fields = Fixture.field("FULL", Fixture.zstring(name)) + Fixture.field("ACBS", stats)
            + Fixture.field("RNAM", Fixture.u32(female ? 0x71 : 0x70))
            + Fixture.field("VTCK", Fixture.u32(female ? 0x81 : 0x80))
        if let template {
            fields += Fixture.field("TPLT", Fixture.u32(template))
        }
        return try ActorBase(
            record: Fixture.parseRecord(
                Fixture.record("NPC_", formID: form.rawValue, data: fields)
            ),
            localized: false
        )
    }

    private func setRecords() throws {
        let entry = Fixture.field("LVLO", Fixture.words([1, Self.picked.rawValue, 1]))
        let list = try LeveledList(record: Fixture.parseRecord(Fixture.record(
            "LVLN", formID: 0x90, data: Fixture.field("LVLF", Fixture.u8(0)) + entry
        )))
        let records = FakeMenuRecords()
        records.actorValueBaselines = try ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(
                actors: [
                    Self.placed.rawValue: Self.npc(
                        Self.placed, name: "Bandit", female: false, template: 0x90
                    ),
                    Self.picked.rawValue: Self.npc(
                        Self.picked, name: "Marauder", female: true, template: nil
                    )
                ],
                leveledActors: [0x90: list]
            ),
            races: [:]
        ))
        host.menuRecords = records
        host.fakeWorldState.leveledRollResult = LeveledRoll(
            seed: 1, playerLevel: 1, encounterLevel: 1
        )
    }

    /// With "use traits" alone, the picked record gives the race, sex, and voice, and the
    /// placed record keeps its name.
    @Test func eachFieldFollowsItsTemplateFlag() throws {
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        #expect(menus.leveledActorBase(of: Self.actor, base: Self.placed) == nil, "no records")
        try setRecords()
        host.fakeMapWorld.textValueKindResult = "a name"
        let base = try #require(menus.leveledActorBase(of: Self.actor, base: Self.placed))
        #expect(base == LeveledActorBase(
            placed: Self.placed, sex: 1, race: FormID(0x71), voiceType: FormID(0x81),
            baseData: .init(name: "a name", isPicked: false)
        ))
        #expect(host.fakeMapWorld.textValueKindCalls.last?.value == .inline("Bandit"))
    }

    @Test func anActorWithoutALeveledListHasNone() throws {
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        try setRecords()
        #expect(menus.leveledActorBase(of: Self.actor, base: Self.picked) == nil)
        #expect(menus.leveledActorBase(of: Self.actor, base: FormID(0x99)) == nil, "no NPC_")
    }
}
