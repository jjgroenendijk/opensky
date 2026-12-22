// What `RemoveAllItems` takes, what it leaves, and which owners the items get.

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct RemoveAllItemsTests {
    private typealias Fixture = InventoryBaselineFixture

    /// The player's quest items stay, unless a quest object alias of the quest holds the
    /// target.
    @Test func onlyThePlayerKeepsItsQuestItems() throws {
        let scene = try GearRoutineTests.scene()
        let world = scene.harness.world
        let items = scene.items
        world.questItems = [Fixture.sword]
        #expect(items.scriptAddItem(Fixture.sword, count: 1, to: .player))
        #expect(items.scriptAddItem(Fixture.cuirass, count: 1, to: .player))
        #expect(items.scriptRemoveAllItems(from: .player, to: nil).value)
        #expect(items.scriptItemCount(Fixture.sword, in: .player) == 1)
        #expect(items.scriptItemCount(Fixture.cuirass, in: .player) == 0)

        world.questTarget = scene.actor
        #expect(items.scriptRemoveAllItems(from: .player, to: scene.actor).value)
        #expect(items.scriptItemCount(Fixture.sword, in: .player) == 0)
        #expect(items.scriptRemoveAllItems(from: scene.actor, to: nil).value)
        #expect(items.scriptItemCount(Fixture.sword, in: scene.actor) == 0)
    }

    /// The guard gives its outfit and its weapons away, and dresses again at its next run.
    @Test func anActorIsLeftBareUntilTheNextGearChoice() throws {
        let scene = try GearRoutineTests.scene()
        let inventory = try #require(scene.harness.coordinator.equipment?.inventory)
        let emptied = scene.items.scriptRemoveAllItems(from: scene.actor, to: .player)
        #expect(emptied.value)
        #expect(emptied.commands.count == 1)
        #expect(scene.worn.isEmpty)
        #expect(inventory.count(of: Fixture.cuirass, in: .player) == 2)
        #expect(inventory.outfitPieces(Fixture.guardOutfit, of: .player).isEmpty)

        #expect(scene.items.scriptDressAfterAdd(on: scene.actor).value)
        #expect(scene.worn == [Fixture.cuirass, Fixture.helmet])
    }

    @Test func aLockedPieceStaysOn() throws {
        let scene = try GearRoutineTests.scene()
        #expect(scene.items.scriptEquipItem(
            Fixture.helmet, on: scene.actor, preventRemoval: true
        ).value)
        #expect(scene.items.scriptRemoveAllItems(from: scene.actor, to: nil).value)
        #expect(scene.worn == [Fixture.helmet])
        #expect(scene.items.scriptItemCount(Fixture.helmet, in: scene.actor) == 1)
        #expect(scene.items.scriptItemCount(Fixture.cuirass, in: scene.actor) == 0)
    }

    /// With `abKeepOwnership` the guard owns what had no owner, except gold. Without it no
    /// owner is added, and an owner stays.
    @Test func keepOwnershipAddsTheHolderAsOwner() throws {
        for keeps in [true, false] {
            let scene = try GearRoutineTests.scene()
            let inventory = try #require(scene.harness.coordinator.equipment?.inventory)
            let holder = try #require(scene.items.scriptHolder(scene.actor))
            let shopkeeper = ItemOwner(form: FormID(0x3000), rank: nil)
            var owned = ItemCopy()
            owned.owner = shopkeeper
            try inventory.add(Fixture.gauntlets, count: 1, to: holder, copies: [owned])
            try inventory.add(Fixture.gold, count: 5, to: holder)
            #expect(scene.items.scriptRemoveAllItems(
                from: scene.actor, to: .player, keepOwnership: keeps
            ).value)
            #expect(inventory.copies(of: Fixture.gauntlets, in: .player)
                .map(\.owner) == [shopkeeper])
            #expect(inventory.copies(of: Fixture.sword, in: .player).map(\.owner)
                == [keeps ? ItemOwner(form: Fixture.armedActor, rank: nil) : nil])
            let goldIsPlain = inventory.copies(of: Fixture.gold, in: .player).allSatisfy(\.isPlain)
            #expect(goldIsPlain)
        }
    }
}
