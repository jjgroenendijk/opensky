// One star for each gear class: the highest shown number, then the price.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMenus
import Testing

struct BestInClassTests {
    private typealias Candidate = BestInClass.Candidate

    @Test func theClassFollowsTheWeaponKind() {
        #expect(GearClass(.oneHandDagger) == .oneHanded)
        #expect(GearClass(.twoHandAxe) == .twoHanded)
        #expect(GearClass(.crossbow) == GearClass(.bow))
        #expect(GearClass(.staff) == nil)
        #expect(GearClass(nil) == nil)
    }

    @Test func theRatingWinsThenThePriceThenTheFirstRow() {
        let rows = [
            Candidate(gearClass: .oneHanded, rating: 8, value: 50),
            Candidate(gearClass: .oneHanded, rating: 9, value: 10),
            Candidate(gearClass: .oneHanded, rating: 9, value: 20),
            Candidate(gearClass: .oneHanded, rating: 9, value: 20),
            Candidate(gearClass: .armour(slot: 2), rating: 0, value: 500), nil
        ]
        #expect(BestInClass.best(rows, split: rows.count) == [2])
        #expect(BestInClass.best(rows, split: 2) == [2])
        #expect(BestInClass.best(rows, split: 3) == [3], "the player's row wins a full tie")
    }

    private static func items() throws -> ItemDefinitionStore {
        let sword = { (formID: UInt32, damage: UInt16) in
            ESMFixture.record("WEAP", formID: formID, data: ESMFixture.field(
                "DATA", InventoryFixture.weaponData(value: 25, weight: 9, damage: damage)
            ) + ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
                animation: 1, speed: 1, reach: 1, flags: 0
            )))
        }
        let boots = ESMFixture.record("ARMO", formID: 0x30, data: ESMFixture.field(
            "BOD2", ESMFixture.words([1 << 7, 1])
        ) + ESMFixture.field(
            "DATA", InventoryFixture.valueWeightData(value: 25, weight: 5)
        ) + ESMFixture.field("DNAM", ESMFixture.words([500])))
        let arrow = ESMFixture.record("AMMO", formID: 0x40, data: ESMFixture.field(
            "DATA", InventoryFixture.ammoData(
                projectile: 0, flags: 0, damage: 8, value: 1, weight: 0
            )
        ))
        return try ItemDefinitionStore(
            file: ESMFixture.plugin(records: [sword(0x10, 7), sword(0x11, 8), boots, arrow])
        )
    }

    private static func list(_ items: [UInt32]) -> InventoryMenuModel {
        InventoryMenuModel(
            allEntries: items.map { item in
                InventoryMenuEntry(
                    item: FormID(item), name: "\(item)", count: 1, weight: 1, value: 25,
                    isEquipped: false, family: nil
                )
            },
            categories: [], carriedWeight: 0, gold: 0
        )
    }

    @Test func theRowsWithTheBestShownNumbersGetTheStar() throws {
        let items = try Self.items()
        var model = Self.list([0x10, 0x11, 0x30, 0x40, 0x99])
        model.markBestInClass(BestInClass(items: items, stats: .base))
        #expect(model.allEntries.map(\.isBestInClass) == [false, true, true, true, false])
        let row = InventoryMenuMovieBridge.row(for: model.allEntries[1], index: 1)
        #expect(row["bestInClass"] == .boolean(true))

        let shown = ShownGearStats(
            damage: { item, _ in item == FormID(0x10) ? 12 : nil }, armour: { _, _ in 0 }
        )
        model.markBestInClass(BestInClass(items: items, stats: shown))
        #expect(model.allEntries.map(\.isBestInClass) == [true, false, false, true, false])
    }

    @Test func aContainerAndThePlayerShareOneStar() throws {
        let items = try Self.items()
        var model = ContainerMenuModel(
            mode: .container, container: Self.list([0x10, 0x30]), player: Self.list([0x11]),
            pricing: .vanilla, containerName: "Chest"
        )
        model.markBestInClass(BestInClass(items: items, stats: .base))
        #expect(model.container.allEntries.map(\.isBestInClass) == [false, true])
        #expect(model.player.allEntries.map(\.isBestInClass) == [true])
    }

    /// The container menu sends `isStealing` on every row; other menus leave it out.
    @Test func onlyTheContainersRowsCanBeATheft() {
        var model = ContainerMenuModel(
            mode: .container, container: Self.list([0x10, 0x30]), player: Self.list([0x10]),
            pricing: .vanilla, containerName: "Chest"
        )
        let row = { (entry: InventoryMenuEntry) in
            InventoryMenuMovieBridge.row(for: entry, index: 0)["isStealing"]
        }
        #expect(model.container.allEntries.allSatisfy { row($0) == nil })
        model.markTheft { $0.item == FormID(0x10) }
        #expect(model.container.allEntries.map(row) == [.boolean(true), .boolean(false)])
        #expect(model.player.allEntries.map(row) == [.boolean(false)])
    }
}
