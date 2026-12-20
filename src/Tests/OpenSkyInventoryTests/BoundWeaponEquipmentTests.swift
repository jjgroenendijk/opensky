// Bound weapons (`WEAP` flags-2 0x2000) leave the inventory when put away and stay on
// through a bulk unequip. See docs/skyrim/formats/item-records.md.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct BoundWeaponEquipmentTests {
    private typealias Fixture = InventoryBaselineFixture
    private let player = InventoryHolder.player

    /// The fixture's catalog with the sword marked as a bound weapon.
    private func makeBoundSwordRuntime(_ store: WorldStateStore) throws -> EquipmentRuntime {
        let catalog = try EquipmentCatalog.build(from: ESMFile(data: Fixture.pluginBytes()))
        var items = catalog.items
        items[Fixture.sword.rawValue]?.weaponFlags.insert(.boundWeapon)
        return try EquipmentRuntime(
            inventory: InventoryRuntime(store: store, baselines: Fixture.resolver()),
            catalog: EquipmentCatalog(items: items, equipSlots: catalog.equipSlots)
        )
    }

    @Test func aBoundWeaponLeavesTheInventoryWhenPutAway() throws {
        let equipment = try makeBoundSwordRuntime(WorldStateStore())
        try equipment.inventory.add(Fixture.sword, count: 1, to: player)
        try equipment.equip(Fixture.sword, on: player)

        #expect(equipment.unequip(Fixture.sword, on: player))
        #expect(equipment.inventory.count(of: Fixture.sword, in: player) == 0)
    }

    @Test func unequipAllKeepsABoundWeapon() throws {
        let equipment = try makeBoundSwordRuntime(WorldStateStore())
        for item in [Fixture.cuirass, Fixture.sword] {
            try equipment.inventory.add(item, count: 1, to: player)
            try equipment.equip(item, on: player)
        }

        #expect(equipment.unequipAll(on: player))
        #expect(equipment.equipped(on: player) == [Fixture.sword])
    }
}
