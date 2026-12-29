// A script changes the race of an NPC (docs/skyrim/magic/archetypes.md#summons-races-and-feeding).

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct ActorRaceChangeTests {
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x31)
    private static let base = FormID(0x10)
    private static let nord = FormID(0x70)
    private static let werewolf = FormID(0x71)

    private let host = MenuHost()
    private let itemUse = FakeMagicItemUsePort()
    private let runtime = FakePapyrusWorldRuntimePort()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let menus: MenuWorldAdapter

    init() throws {
        menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        let fields = ESMFixture.field("ACBS", Data(count: 24))
            + ESMFixture.field("RNAM", ESMFixture.u32(Self.nord.rawValue))
        let npc = try ActorBase(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "NPC_", formID: Self.base.rawValue, data: fields
            )),
            localized: false
        )
        let records = FakeMenuRecords()
        records.actorValueBaselines = ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(actors: [Self.base.rawValue: npc], leveledActors: [:]),
            races: [:]
        ))
        host.menuRecords = records
        bridge.baseObjectResult = Self.base
        host.fakeScripts.bridge = bridge
        host.fakeScripts.runtime = runtime
        host.fakeMagic.itemUse = itemUse
        setPresentRace(nil)
    }

    private func setPresentRace(_ race: FormID?) {
        var roll = LeveledRoll(seed: 1, playerLevel: 1, encounterLevel: 1)
        roll.race = race
        host.fakeWorldState.leveledRollResult = roll
        host.fakeWorldState.frozenLeveledRollResult = race.map {
            FrozenLeveledRoll(playerLevel: nil, race: $0)
        }
    }

    @Test func aNewRaceIsStoredAndTheScriptHearsOfIt() {
        #expect(menus.setRace(of: Self.actor, to: Self.werewolf))
        let stored = host.fakeWorldState.setCalls.compactMap { $0.component as? ActorRaceState }
        #expect(stored == [ActorRaceState(race: Self.werewolf, base: Self.base)])
        #expect(bridge.publishLeveledEditsCallCount == 1)
        #expect(itemUse.changeRaceCalls.map(\.new) == [Self.werewolf])
        #expect(runtime.queueRaceSwitchCompleteCalls == [Self.actor])
    }

    @Test func noRaceGivesTheFirstOneBack() {
        setPresentRace(Self.werewolf)
        #expect(menus.race(of: Self.actor) == Self.werewolf)
        #expect(menus.setRace(of: Self.actor, to: nil))
        #expect(host.fakeWorldState.resetKindForCalls.map(\.kind) == [.actorRace])
        #expect(itemUse.changeRaceCalls.map(\.new) == [Self.nord])
    }

    /// Another actor of the base holds the changed race.
    @Test func aNewRaceOfTheBaseReplacesTheOldOne() {
        let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x32)
        host.fakeWorldState.sortedDirtyKeysResult = [other]
        host.fakeWorldState.componentResult = ActorRaceState(race: Self.nord, base: Self.base)
        #expect(menus.setRace(of: Self.actor, to: Self.werewolf))
        #expect(host.fakeWorldState.resetKindForCalls.map(\.key) == [other])
    }

    @Test func theSameRaceChangesNothing() {
        #expect(menus.setRace(of: Self.actor, to: Self.nord))
        #expect(host.fakeWorldState.setCalls.isEmpty)
        #expect(runtime.queueRaceSwitchCompleteCalls.isEmpty)
    }

    @Test func aDeadActorKeepsItsRace() {
        var delta = ReferenceStateDelta()
        _ = delta.set(ActorDeathState(isDead: true).erased)
        host.fakeWorldState.deltaResult = delta
        #expect(!menus.setRace(of: Self.actor, to: Self.werewolf))
        #expect(host.fakeWorldState.setCalls.isEmpty)
    }
}
