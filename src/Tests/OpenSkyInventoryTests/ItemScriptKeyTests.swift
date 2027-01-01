// Which copies of a scripted item get script instances, and which copy leaves first
// (docs/skyrim/scripting/script-lifetime.md#a-scripted-item).

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ItemScriptKeyTests {
    private typealias Fixture = InventoryBaselineFixture
    private typealias Items = WorldItemRuntimeTests
    private static let sword = Fixture.sword
    private static let place = DropPlacement(location: Items.cell, position: SIMD3(1, 2, 3))
    private static let chest = InventoryHolder(key: .generated(5), owner: .generated)

    private static func inventory() throws -> InventoryRuntime {
        let inventory = try InventoryRuntime(
            store: WorldStateStore(), baselines: Fixture.resolver()
        )
        inventory.scriptedItems.isScripted = { $0 == sword }
        return inventory
    }

    private static func scripts(
        _ inventory: InventoryRuntime, _ holder: InventoryHolder = .player
    ) -> [ReferenceKey?] {
        inventory.copies(of: sword, in: holder).map(\.script)
    }

    private static func copy(_ id: UInt64, level: Int32 = 0) -> ItemCopy {
        var copy = ItemCopy(level: level)
        copy.script = .generated(id)
        return copy
    }

    /// `AddItem` of 5 makes one numbered copy and four plain units. The next step gives the
    /// four their own numbers.
    @Test func anAddMakesOneNumberAndTheStepTheOthers() throws {
        let inventory = try Self.inventory()
        try inventory.add(
            Self.sword, count: 5, to: .player,
            copies: inventory.scripted([], of: Self.sword, count: 5)
        )
        #expect(Set(Self.scripts(inventory).compactMap(\.self)).count == 1)
        #expect(Self.scripts(inventory).count { $0 == nil } == 4)
        inventory.addScriptsToItems(of: .player)
        #expect(Set(Self.scripts(inventory).compactMap(\.self)).count == 5)
        let before = Self.scripts(inventory)
        inventory.addScriptsToItems(of: .player)
        #expect(Self.scripts(inventory) == before, "every unit has a number")
    }

    @Test func anItemWithoutScriptsStaysPlain() throws {
        let inventory = try Self.inventory()
        let lockpick = Fixture.lockpick
        #expect(inventory.scripted([], of: lockpick, count: 2).isEmpty)
        try inventory.add(lockpick, count: 2, to: .player)
        inventory.addScriptsToItems(of: .player)
        #expect(inventory.copies(of: lockpick, in: .player) == [.plain, .plain])
    }

    /// An owner makes one stack of the units, and they share one instance.
    @Test func ownedUnitsShareOneNumber() throws {
        let inventory = try Self.inventory()
        var owned = ItemCopy()
        owned.owner = ItemOwner(form: FormID(0x3000), rank: nil)
        let copies = inventory.scripted([owned, owned, owned], of: Self.sword, count: 3)
        #expect(copies.count == 3)
        #expect(Set(copies.map(\.script)).count == 1)
        #expect(copies.first?.script != nil)
    }

    /// The taken units keep the instance; the units left behind have none.
    @Test func aSplitStackLeavesNoScriptBehind() throws {
        let inventory = try Self.inventory()
        try inventory.add(
            Self.sword, count: 3, to: .player,
            copies: Array(repeating: Self.copy(7), count: 3)
        )
        try inventory.transfer(Self.sword, count: 1, from: .player, to: Self.chest)
        #expect(Self.scripts(inventory, Self.chest) == [.generated(7)])
        #expect(Self.scripts(inventory) == [nil, nil])
    }

    /// Plain units leave first, then the separate copies, the newest first, worn last.
    @Test func theOrderOfAMove() {
        let state = ItemCopyState(copies: [Self.sword.rawValue: [
            Self.copy(1, level: 3), Self.copy(2), Self.copy(3)
        ]])
        let order = { (order: ItemTakeOrder) in
            state.taking(4, of: Self.sword, held: 4, order: order).taken.map(\.script)
        }
        let one = ReferenceKey.generated(1), two = ReferenceKey.generated(2)
        let three = ReferenceKey.generated(3)
        #expect(order(ItemTakeOrder(worn: 1)) == [nil, three, two, one])
        #expect(order(ItemTakeOrder(row: Self.copy(2), worn: 1)) == [two, nil, three, one])
    }

    /// The menu takes the newest separate copy of the row, before the row's plain units.
    @Test func aSaleTakesTheNewestCopyOfTheRow() {
        let state = ItemCopyState(copies: [Self.sword.rawValue: [Self.copy(1), Self.copy(2)]])
        let sale = { (count: Int32, worn: Int) in
            state.taking(
                count, of: Self.sword, held: 3,
                order: ItemTakeOrder(row: .plain, isMenuMove: true, worn: worn)
            ).taken.map(\.script)
        }
        #expect(sale(1, 0) == [.generated(2)])
        #expect(sale(2, 0) == [nil, .generated(2)], "one copy is less than the amount")
    }

    /// The chosen row is the worn sword, so the menu takes it off although another row stays.
    @Test func aMenuTakesAWornCopyOffFirst() throws {
        let inventory = try Self.inventory()
        let chest = InventoryHolder(key: .generated(5), owner: .generated)
        let worn = ItemCopy(level: 2)
        try inventory.add(Self.sword, count: 2, to: .player, copies: [worn])
        inventory.equip(Self.sword, on: .player)
        try inventory.movingRow(worn, of: Self.sword, in: .player) {
            try inventory.transfer(Self.sword, count: 1, from: .player, to: chest)
        }
        #expect(inventory.copies(of: Self.sword, in: chest) == [worn])
        #expect(inventory.inventory(of: .player).equipped.isEmpty)
    }

    @Test func aScriptWearsThePlainUnitFirst() throws {
        let inventory = try Self.inventory()
        try inventory.add(Self.sword, count: 2, to: .player, copies: [Self.copy(1, level: 2)])
        inventory.chooseForScript(Self.sword, in: .player)
        #expect(Self.scripts(inventory) == [nil, .generated(1)])
        try inventory.remove(Self.sword, count: 1, from: .player)
        try inventory.add(Self.sword, count: 1, to: .player, copies: [Self.copy(2)])
        inventory.chooseForScript(Self.sword, in: .player)
        #expect(Self.scripts(inventory).first == .generated(2), "then the newest copy")
    }

    /// A plugin's item can come back at a cell reset, so the held copy gets a key of its own.
    /// The dropped one takes that key, and keeps it at the next pick-up.
    @Test func aPickUpAndADropKeepOneKey() throws {
        let harness = try Items.standardHarness()
        let runtime = harness.runtime
        runtime.inventory.scriptedItems.isScripted = { $0 == Fixture.lockpick }
        _ = try runtime.take(Items.interaction(
            reference: Items.looseItem, base: Fixture.lockpick, action: .take
        ))
        let keys = Set(runtime.inventory.copies(of: Fixture.lockpick, in: .player).map(\.script))
        let key = try #require(keys.compactMap(\.self).first)
        #expect(keys.count == 1, "one reference is one stack")
        guard case .generated = key else {
            Issue.record("the held copy kept the key of the placed item")
            return
        }
        let held = runtime.inventory.count(of: Fixture.lockpick, in: .player)
        #expect(try runtime.drop(Fixture.lockpick, count: held, at: Self.place) == key)
        #expect(runtime.pickedUpCopies(of: Fixture.lockpick, count: 1, from: key)
            .map(\.script) == [key])
    }
}

extension ItemScriptKeyTests {
    /// The step works on the player and on a resident chest, and on nothing else.
    @Test func theStepNeedsAHolderOfItems() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let items = harness.coordinator.scriptItems
        #expect(items.scriptAddScripts(toItemsOf: .player))
        #expect(!items.scriptAddScripts(toItemsOf: .generated(99)))
        let chest = Items.entry(formID: FormID(0x711), base: Fixture.chest)
        let notAChest = Items.entry(formID: FormID(0x712), base: Fixture.sword)
        harness.references.index = RuntimeReferenceIndex(entries: [chest, notAChest])
        #expect(items.scriptAddScripts(toItemsOf: chest.key))
        #expect(!items.scriptAddScripts(toItemsOf: notAChest.key))
    }
}
