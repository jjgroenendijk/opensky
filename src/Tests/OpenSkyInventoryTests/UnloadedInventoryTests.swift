// Scripts and conditions reach the items of a holder whose cell is not loaded
// (docs/skyrim/scripting/condition-functions-unloaded.md#items).

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct UnloadedInventoryTests {
    private typealias Fixture = InventoryBaselineFixture
    private typealias Items = WorldItemRuntimeTests

    /// The NPC of the gear tests, in a cell that is not loaded.
    private static func farScene(
        base: FormID = Fixture.armedActor
    ) throws -> GearRoutineTests.Scene {
        let scene = try GearRoutineTests.scene(base: base)
        let references = scene.harness.references
        let entry = try #require(references.index[scene.actor])
        references.index = RuntimeReferenceIndex(entries: [])
        references.pluginPlacements[scene.actor] = PluginPlacement(entry: entry, home: Items.cell)
        scene.harness.world.builtActors = []
        return scene
    }

    @Test func aScriptChangesAnUnloadedChestAndTheChangeStays() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let scripts = harness.coordinator.scriptItems
        let entry = Items.entry(formID: FormID(0x0000_0711), base: Fixture.chest)
        harness.references.pluginPlacements[entry.key] = PluginPlacement(
            entry: entry, home: Items.cell
        )
        #expect(scripts.scriptItemCount(Fixture.sword, in: entry.key) == 0)
        #expect(scripts.scriptAddItem(Fixture.sword, count: 3, to: entry.key))
        #expect(scripts.scriptItemCount(Fixture.sword, in: entry.key) == 3)
        #expect(scripts.scriptRemoveItem(
            Fixture.sword, count: 1, from: entry.key, to: .player
        ).value)
        #expect(scripts.scriptItemCount(Fixture.sword, in: .player) == 1)
        #expect(scripts.scriptRemoveItem(
            Fixture.sword, count: 1, from: .player, to: entry.key
        ).value)

        harness.references.index = RuntimeReferenceIndex(entries: [entry])
        #expect(scripts.scriptItemCount(Fixture.sword, in: entry.key) == 3)
        harness.references.index = RuntimeReferenceIndex(entries: [])
        #expect(scripts.scriptRemoveAllItems(from: entry.key, to: nil).value)
        #expect(scripts.scriptItemCount(Fixture.sword, in: entry.key) == 0)
    }

    @Test func anActorThatWasNeverBuiltWearsNothingAndLacksItsOutfit() throws {
        let scene = try Self.farScene()
        let conditions = scene.harness.coordinator.itemConditions
        #expect(scene.items.scriptItemCount(Fixture.sword, in: scene.actor) == 1)
        #expect(scene.items.scriptItemCount(Fixture.cuirass, in: scene.actor) == 0)
        #expect(conditions.conditionIsEquipped(Fixture.cuirass, on: scene.actor) == false)
        #expect(!scene.items.scriptRemoveItem(
            Fixture.cuirass, count: 1, from: scene.actor, to: .player
        ).commands.contains { _ in true })

        // The outfit names the cuirass itself and through its list.
        scene.harness.world.builtActors = [scene.actor]
        #expect(scene.items.scriptItemCount(Fixture.cuirass, in: scene.actor) == 2)
        #expect(conditions.conditionIsEquipped(Fixture.cuirass, on: scene.actor) == true)
    }

    /// The lists are rolled, and the outfits added, before the cell loads.
    @Test func anActorWithALeveledListHasItsItemsFromTheStart() throws {
        let scene = try Self.farScene(base: Fixture.lootedActor)
        #expect(scene.items.scriptItemCount(Fixture.gold, in: scene.actor) == 5)
        let inventory = try #require(scene.harness.coordinator.runtime?.inventory)
        let holder = try #require(scene.items.storedHolder(scene.actor))
        #expect(scene.items.heldStacks(of: holder) == inventory.inventory(of: holder).stacks)
        #expect(scene.items.heldStacks(of: holder).count > 1)
    }

    /// The routine runs after `AddItem`, but after `RemoveItem` only with 3D.
    @Test func anUnloadedActorDressesAfterAnAddOnly() throws {
        let scene = try Self.farScene()
        #expect(scene.items.scriptAddItem(Fixture.lockpick, count: 1, to: scene.actor))
        #expect(scene.items.scriptDressAfterAdd(on: scene.actor).value)
        let conditions = scene.harness.coordinator.itemConditions
        #expect(conditions.conditionIsEquipped(Fixture.cuirass, on: scene.actor) == true)
        #expect(scene.items.scriptRemoveItem(
            Fixture.cuirass, count: 1, from: scene.actor, to: nil
        ).value)
        #expect(scene.harness.coordinator.waitingToDress.isEmpty)
    }

    @Test func aWeaponOnlyInTheLeftHandIsNotEquippedForACondition() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let equipment = try #require(harness.coordinator.equipment)
        let conditions = harness.coordinator.itemConditions
        try equipment.inventory.add(Fixture.sword, count: 2, to: .player)
        try equipment.equip(Fixture.sword, on: .player, hand: .leftHand)
        #expect(conditions.conditionIsEquipped(Fixture.sword, on: .player) == false)
        #expect(harness.coordinator.scriptItems.scriptIsEquipped(Fixture.sword, on: .player)
            == true)
        try equipment.equip(Fixture.sword, on: .player)
        #expect(conditions.conditionIsEquipped(Fixture.sword, on: .player) == true)
    }
}
