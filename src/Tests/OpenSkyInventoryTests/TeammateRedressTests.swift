// A follower dresses again when armour or a weapon changes hands with the player: it
// wears the best armour in each slot and its best weapon.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
import Testing

@MainActor
struct TeammateRedressTests {
    private typealias Fixture = InventoryBaselineFixture

    @Test func aGiftOfArmourDressesTheFollower() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let coordinator = harness.coordinator
        let inventory = try #require(coordinator.equipment?.inventory)
        let follower = InventoryHolder(key: .generated(42), owner: .generated)
        try inventory.add(Fixture.helmet, count: 1, to: follower)
        try inventory.add(Fixture.cuirass, count: 1, to: follower)
        try inventory.add(Fixture.sword, count: 1, to: follower)
        try inventory.add(Fixture.lockpick, count: 1, to: follower)
        let trades = coordinator.teammateTrades
        #expect(!trades.redress(follower, after: Fixture.lockpick))
        #expect(coordinator.equipment?.equipped(on: follower).isEmpty == true)
        #expect(trades.redress(follower, after: Fixture.cuirass))
        let worn = Set(coordinator.equipment?.equipped(on: follower) ?? [])
        #expect(worn == [Fixture.helmet, Fixture.cuirass, Fixture.sword])
    }

    /// The dearer of two equal cuirasses wins, but not over one a script locked on.
    @Test func aLockedPieceStaysOnAndABetterGoldValueWinsATie() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let coordinator = harness.coordinator
        let equipment = try #require(coordinator.equipment)
        let follower = InventoryHolder(key: .generated(44), owner: .generated)
        for item in [Fixture.cuirass, Fixture.leatherCuirass, Fixture.helmet] {
            try equipment.inventory.add(item, count: 1, to: follower)
        }
        try equipment.equip(Fixture.leatherCuirass, on: follower)
        coordinator.teammateTrades.redress(follower, after: Fixture.cuirass)
        #expect(Set(equipment.equipped(on: follower)) == [Fixture.cuirass, Fixture.helmet])
        try equipment.equip(Fixture.leatherCuirass, on: follower, preventRemoval: true)
        coordinator.teammateTrades.redress(follower, after: Fixture.cuirass)
        #expect(Set(equipment.equipped(on: follower)) == [Fixture.leatherCuirass, Fixture.helmet])
        #expect(equipment.removalLocks(on: follower) == [Fixture.leatherCuirass])
    }

    /// A follower with an actor base keeps the weapon choice of its records.
    @Test func aPlacedFollowerPutsItsOutfitAndBestWeaponOn() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let coordinator = harness.coordinator
        let equipment = try #require(coordinator.equipment)
        let follower = InventoryHolder(
            key: .plugin(name: "skyrim.esm", objectID: 0x0BAD),
            owner: .actor(base: Fixture.armedActor)
        )
        try equipment.inventory.add(Fixture.gauntlets, count: 1, to: follower)
        #expect(coordinator.teammateTrades.redress(follower, after: Fixture.gauntlets))
        let worn = Set(equipment.equipped(on: follower))
        #expect(worn.isSuperset(of: [Fixture.cuirass, Fixture.gauntlets, Fixture.greatsword]))
        #expect(!worn.contains(Fixture.sword))
    }

    @Test func takingEverythingDressesWhatIsLeft() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let coordinator = harness.coordinator
        let inventory = try #require(coordinator.equipment?.inventory)
        let follower = InventoryHolder(key: .generated(43), owner: .generated)
        try inventory.add(Fixture.cuirass, count: 1, to: follower)
        _ = try coordinator.equipment?.equip(Fixture.cuirass, on: follower)
        _ = coordinator.teammateTrades.takeAllFromTeammate(follower)
        #expect(inventory.count(of: Fixture.cuirass, in: .player) == 1)
        #expect(coordinator.equipment?.equipped(on: follower).isEmpty == true)
    }
}
