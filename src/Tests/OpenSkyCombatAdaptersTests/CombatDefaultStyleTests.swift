// An actor that names no combat style fights by the default object's.
// Rules: docs/skyrim/formats/combat-style.md#actors.

import Foundation
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct CombatDefaultStyleTests {
    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    private static func style(_ formID: UInt32, offensive: Float) -> Data {
        ESMFixture.record(
            "CSTY", formID: formID, data: ESMFixture.field("CSGD", ESMFixture.f32(offensive, 0.5))
        )
    }

    @Test func anActorWithoutAStyleHasTheDefaultOneAndAPackageComesFirst() throws {
        let host = CombatHost()
        let records = FakeCombatRecords()
        host.combatRecords = records
        records.actorValueBaselines = try FakeCombatRecords.baselines(
            race: FakeCombatRecords.race(formID: 0x200, flags: []), pluginName: "base.esm"
        )
        let defaults = Data("CSTY".utf8) + ESMFixture.u32(0x3D)
        records.presentationRecords = try PresentationRecordStore(plugins: [(
            name: "base.esm",
            file: ESMFixture.plugin(records: [
                Self.style(0x3D, offensive: 0.25), Self.style(0x50, offensive: 0.75),
                ESMFixture.record(
                    "DOBJ", formID: 0x31, data: ESMFixture.field("DNAM", defaults)
                )
            ])
        )])
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.foe, subject: .actor(base: FormID(0x20))
        )
        host.fakeWorldState.leveledRollResult = LeveledRoll(
            seed: 1, playerLevel: 1, encounterLevel: 1
        )
        let reads = CombatWorldAdapter(game: host).actorFacts
        #expect(reads.combatStyle(of: Self.foe)?.offensiveMultiplier == 0.25)
        let packaged = reads.combatStyle(of: Self.foe, packageStyle: FormID(0x50))
        #expect(packaged?.offensiveMultiplier == 0.75)
        host.fakeWorldState.componentResult = ReferenceCombatStyle(
            style: .plugin(name: "base.esm", objectID: 0x3D)
        )
        let own = reads.combatStyle(of: Self.foe, packageStyle: FormID(0x50))
        #expect(own?.offensiveMultiplier == 0.25, "the actor's own style comes first")
        host.fakeWorldState.componentResult = ReferenceCombatStyle(
            style: .plugin(name: "gone.esp", objectID: 0x3D)
        )
        let missing = reads.combatStyle(of: Self.foe, packageStyle: FormID(0x50))
        #expect(missing?.offensiveMultiplier == 0.75)
    }
}
