// Who a victim blames for a hit with a cause
// (docs/skyrim/scripting/papyrus-world-reads.md#setactorcause).

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkySessionTesting
import Testing

@MainActor
struct EffectsTrapBlameTests {
    private let host = CombatHost()
    private let adapter: EffectsWorldAdapter

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    init() {
        adapter = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    /// The flag is read from what an NPC holds in its right hand too.
    @Test func anNPCsNonHostileWeaponMakesNoAssault() throws {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero
        )
        let use = ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
            animation: 1, speed: 1, reach: 1, flags: 0, moreFlags: 0x1000
        ))
        host.fakeCombat.items = try ItemDefinitionStore(file: ESMFixture.plugin(records: [
            ESMFixture.record("WEAP", formID: 0x55, data: ESMFixture.field(
                "DATA", InventoryFixture.weaponData(value: 25, weight: 9, damage: 7)
            ) + use)
        ]))
        host.fakeInventory.scriptItems.scriptEquippedWeaponResult = .some(FormID(0x55))
        adapter.noteTrapHit(on: Self.actor, by: Self.other, damage: 5)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
        #expect(host.fakeInventory.scriptItems.scriptEquippedWeaponCalls.map(\.leftHand) == [false])
        host.fakeInventory.scriptItems.scriptEquippedWeaponResult = .some(nil)
        adapter.noteTrapHit(on: Self.actor, by: Self.other, damage: 5)
        #expect(host.fakeCrime.reportAssaultCalls.map(\.aggressor) == [Self.other])
    }
}
