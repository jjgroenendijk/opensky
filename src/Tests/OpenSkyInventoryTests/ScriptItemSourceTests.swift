// `AddItem` and `RemoveItem` with a form, a form list, a leveled item, and a reference,
// through the coordinator's script port.

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ScriptItemSourceTests {
    private typealias Fixture = InventoryBaselineFixture
    private typealias Items = WorldItemRuntimeTests

    private static let leveledChest = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x720)
    private static let loose = ReferenceKey.plugin(
        name: "skyrim.esm", objectID: Items.looseItem.objectID
    )

    @MainActor
    private struct Harness {
        let coordinator: InventoryCoordinator
        let world: InventoryCoordinatorTests.FakeWorld
        let references: FakeWorldReferences

        var items: InventoryCoordinator.ScriptItems {
            coordinator.scriptItems
        }

        func count(_ item: FormID, _ key: ReferenceKey) -> Int32? {
            items.scriptItemCount(item, in: key)
        }
    }

    private static func harness() throws -> Harness {
        let items = try Items.harness(entries: [
            Items.entry(formID: Items.looseItem, base: Fixture.lockpick, count: 3),
            Items.entry(formID: Items.chestReference, base: Fixture.chest),
            Items.entry(formID: FormID(0x720), base: Fixture.leveledChest)
        ])
        let world = InventoryCoordinatorTests.FakeWorld()
        let coordinator = InventoryCoordinator(
            world: world, lockWorld: FakeLockWorld(),
            data: InventorySessionData(items: items.runtime)
        )
        return Harness(coordinator: coordinator, world: world, references: items.references)
    }

    @Test func aFormAddsNewCopies() throws {
        let harness = try Self.harness()
        let added = harness.items.scriptAdd(.form(Fixture.sword), count: 2, to: .player)
        #expect(added == [InventoryStack(item: Fixture.sword, count: 2)])
        #expect(harness.count(Fixture.sword, .player) == 2)
        #expect(harness.items.scriptAdd(.form(Fixture.sword), count: 1, to: .generated(9)) == nil)
    }

    /// The nested list in it is skipped, and a count of 0 adds nothing.
    @Test func aFormListAddsTheCountOfEachCarryableForm() throws {
        let harness = try Self.harness()
        let list = ScriptItemSource.list([Fixture.sword, FormID(0x0EEE), Fixture.helmet])
        #expect(harness.items.scriptAdd(list, count: 2, to: .player) == [
            InventoryStack(item: Fixture.sword, count: 2),
            InventoryStack(item: Fixture.helmet, count: 2)
        ])
        #expect(harness.items.scriptAdd(list, count: 0, to: .player)?.isEmpty == true)

        let removed = harness.items.scriptRemove(list, count: 1, from: .player, to: nil)
        #expect(removed.value == [
            InventoryStack(item: Fixture.sword, count: 1),
            InventoryStack(item: Fixture.helmet, count: 1)
        ])
        #expect(harness.count(Fixture.helmet, .player) == 1)
    }

    /// "Use all" gives every entry, times the count.
    @Test func aLeveledItemIsRolled() throws {
        let harness = try Self.harness()
        let added = harness.items.scriptAdd(.form(Fixture.bundleList), count: 2, to: .player)
        #expect(added == [
            InventoryStack(item: Fixture.cuirass, count: 2),
            InventoryStack(item: Fixture.helmet, count: 4)
        ])
        #expect(harness.count(Fixture.helmet, .player) == 4)
        let none = harness.items.scriptAdd(.form(Fixture.emptyList), count: 1, to: .player)
        #expect(none?.isEmpty == true)
        #expect(harness.items.scriptAdd(.form(Fixture.bundleList), count: 0, to: .player) == nil)
    }

    /// The chest's entry made two cuirasses and four helmets.
    @Test func aLeveledItemTakesWhatItsEntryMade() throws {
        let harness = try Self.harness()
        let source = ScriptItemSource.form(Fixture.bundleList)
        let removed = harness.items.scriptRemove(
            source, count: 3, from: Self.leveledChest, to: .player
        )
        #expect(removed.value == [
            InventoryStack(item: Fixture.cuirass, count: 2),
            InventoryStack(item: Fixture.helmet, count: 1)
        ])
        #expect(harness.count(Fixture.helmet, Self.leveledChest) == 3)
        #expect(harness.count(Fixture.helmet, .player) == 1)
        #expect(harness.items.scriptRemove(source, count: 1, from: .player, to: nil).value == nil)
    }

    @Test func aReferenceGoesInAndOut() throws {
        let harness = try Self.harness()
        let source = ScriptItemSource.reference(Self.loose)
        #expect(harness.items.scriptRemove(source, count: 1, from: .player, to: nil).value?
            .isEmpty == true)
        let stack = [InventoryStack(item: Fixture.lockpick, count: 3)]
        #expect(harness.items.scriptAdd(source, count: 1, to: .player) == stack)
        let chest = ReferenceKey.plugin(
            name: "skyrim.esm", objectID: Items.chestReference.objectID
        )
        let moved = harness.items.scriptRemove(source, count: 1, from: .player, to: chest)
        #expect(moved.value == stack)
        #expect(!moved.commands.isEmpty)
        #expect(harness.count(Fixture.lockpick, chest) == 6)
    }

    @Test func aFormGivesWhatReallyLeft() throws {
        let harness = try Self.harness()
        _ = harness.items.scriptAdd(.form(Fixture.sword), count: 2, to: .player)
        let source = ScriptItemSource.form(Fixture.sword)
        #expect(harness.items.scriptRemove(source, count: 5, from: .player, to: nil).value
            == [InventoryStack(item: Fixture.sword, count: 2)])
        #expect(harness.items.scriptRemove(source, count: 5, from: .generated(9), to: nil).value
            == nil)
    }
}
