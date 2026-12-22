// `DropObject` from the player and from any other holder, and the reset of the drop fan.

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct InventoryDropTests {
    private typealias Fixture = InventoryBaselineFixture
    private typealias Items = WorldItemRuntimeTests

    @Test func dropObjectDropsWhatThePlayerCarries() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.scriptItems.scriptAddItem(Fixture.sword, count: 2, to: .player))
        #expect(coordinator.scriptItems.scriptDropObject(Fixture.sword, count: 1, from: .player)
            .value == nil)
        harness.world.placement = DropPlacement(
            location: Items.cell, position: .zero, rotation: .zero
        )
        #expect(coordinator.scriptItems.scriptDropObject(Fixture.sword, count: 5, from: .player)
            .value != nil)
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.sword, in: .player) == 0)
        #expect(coordinator.scriptItems.scriptDropObject(Fixture.sword, count: 1, from: .player)
            .value == nil)
        let stranger = ReferenceKey.plugin(name: "test.esp", objectID: 0x99)
        #expect(coordinator.scriptItems.scriptDropObject(Fixture.sword, count: 1, from: stranger)
            .value == nil)
    }

    /// A chest drops from its own place, loaded or not; an item without a model
    /// leaves too.
    @Test func dropObjectWorksForAnyHolder() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let scripts = harness.coordinator.scriptItems
        let loaded = ReferenceKey.plugin(
            name: "skyrim.esm", objectID: Items.chestReference.objectID
        )
        let entry = Items.entry(formID: FormID(0x0000_0711), base: Fixture.chest)
        harness.references.pluginPlacements[entry.key] = PluginPlacement(
            entry: entry, home: Items.cell
        )
        let inventory = try #require(harness.coordinator.runtime?.inventory)
        try inventory.add(Fixture.sword, count: 1, to: #require(scripts.scriptHolder(loaded)))
        let unloaded = InventoryHolder(
            key: entry.key, owner: .container(base: Fixture.chest), cell: Items.cell
        )
        try inventory.add(Fixture.sword, count: 2, to: unloaded)
        #expect(scripts.scriptDropObject(Fixture.sword, count: 1, from: loaded).value == nil)
        for key in [loaded, entry.key] {
            harness.world.holderPlacements[key] = DropPlacement(
                location: Items.cell, position: SIMD3(1, 2, 3), rotation: SIMD3(0, 0, 1)
            )
            let result = scripts.scriptDropObject(Fixture.sword, count: 1, from: key)
            let dropped = try #require(result.value)
            let spawn = inventory.store.component(ReferenceSpawnState.self, for: dropped)
            #expect(spawn?.placement.position == SIMD3(1, 2, 3))
            #expect(spawn?.placement.rotation == SIMD3(0, 0, 1))
        }
        #expect(inventory.count(of: Fixture.sword, in: unloaded) == 1)
        try inventory.add(Fixture.lockpick, count: 1, to: unloaded)
        let held = inventory.count(of: Fixture.lockpick, in: unloaded)
        #expect(inventory.baselines.items.definition(Fixture.lockpick)?.modelPath == nil)
        #expect(scripts.scriptDropObject(Fixture.lockpick, count: 1, from: entry.key).value != nil)
        #expect(inventory.count(of: Fixture.lockpick, in: unloaded) == held - 1)
    }

    /// The player's update runs in no menu, so the drops of one visit to a menu fan out.
    @Test func thePlayersUpdateStartsTheDropFanAgain() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let runtime = try #require(harness.coordinator.runtime)
        var placement = DropPlacement(location: Items.cell, position: .zero)
        placement.keptTurn = 0.5
        try runtime.inventory.add(Fixture.sword, count: 1, to: .player)
        try runtime.drop(Fixture.sword, at: placement)
        harness.coordinator.advanceTorch(delta: 0, swimming: false)
        #expect(runtime.keptDropTurn == 0.5)
        harness.coordinator.advanceTorch(delta: 0.1, swimming: false)
        #expect(runtime.keptDropTurn == nil)
    }
}
