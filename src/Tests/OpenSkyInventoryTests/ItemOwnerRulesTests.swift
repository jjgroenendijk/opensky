// What a take, a drop, a harvest, and a use do with the owner on a copy.

import Foundation
import OpenSkyCrimeInterface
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
struct ItemOwnerRulesTests {
    private typealias Fixture = InventoryBaselineFixture
    private typealias Items = WorldItemRuntimeTests

    private static let shopkeeper = FormID(0x0000_3000)
    private static let loose = ReferenceKey.plugin(
        name: "skyrim.esm", objectID: Items.looseItem.objectID
    )
    private static let place = DropPlacement(location: Items.cell, position: SIMD3(1, 2, 3))

    @MainActor
    private struct Harness {
        let runtime: WorldItemRuntime
        let crime: FakeCopyCrime
        let references: FakeWorldReferences

        var inventory: InventoryRuntime {
            runtime.inventory
        }

        func stolen(_ item: FormID) -> Int32 {
            inventory.judgedInventory(of: .player).stolenCount(of: item)
        }
    }

    private static func harness(
        _ entries: [RuntimeReferenceEntry]? = nil, owned: Bool = false
    ) throws -> Harness {
        let items = try entries.map(Items.harness(entries:)) ?? Items.standardHarness()
        let crime = FakeCopyCrime(owners: [:])
        crime.placeOwner = owned
            ? .actor(.plugin(name: "skyrim.esm", objectID: shopkeeper.objectID)) : nil
        return Harness(
            runtime: WorldItemRuntime(
                inventory: items.runtime.inventory, references: items.references, crime: crime
            ),
            crime: crime, references: items.references
        )
    }

    private static func take(_ harness: Harness) throws -> WorldTakeOutcome {
        try harness.runtime.take(Items.interaction(
            reference: Items.looseItem, base: Fixture.lockpick, action: .take
        ))
    }

    // MARK: - The mark

    /// Friendship changes how a marked copy reads, and never the mark.
    @Test func aStolenCopyIsJudgedEachTimeItIsShown() throws {
        let harness = try Self.harness(owned: true)
        #expect(try Self.take(harness).stolen)
        let owners = harness.inventory.copies(of: Fixture.lockpick, in: .player).map(\.owner?.form)
        #expect(owners == [Self.shopkeeper, Self.shopkeeper, Self.shopkeeper])
        #expect(harness.stolen(Fixture.lockpick) == 3)
        harness.crime.friends = [Self.shopkeeper]
        #expect(harness.stolen(Fixture.lockpick) == 0)
        harness.crime.friends = []
        #expect(harness.stolen(Fixture.lockpick) == 3)
    }

    @Test func anHonestTakeClearsTheOwner() throws {
        let harness = try Self.harness()
        try harness.inventory.add(Fixture.lockpick, count: 1, to: .player, copies: [Self.owned()])
        let dropped = try harness.runtime.drop(Fixture.lockpick, at: Self.place)
        harness.crime.friends = [Self.shopkeeper]
        let verdict = harness.runtime.verdict(on: dropped, item: Fixture.lockpick)
        #expect(!verdict.isTheft)
        #expect(harness.runtime.owned([Self.owned()], after: verdict).map(\.owner) == [nil])
    }

    private static func owned(level: Int32 = 0) -> ItemCopy {
        var copy = ItemCopy(level: level)
        copy.owner = ItemOwner(form: shopkeeper, rank: nil)
        return copy
    }

    @Test func aDroppedCopyIsJudgedByItsOwnOwner() throws {
        let harness = try Self.harness()
        try harness.inventory.add(Fixture.lockpick, count: 1, to: .player, copies: [Self.owned()])
        let dropped = try harness.runtime.drop(Fixture.lockpick, at: Self.place)
        #expect(harness.runtime.verdict(on: dropped, item: Fixture.lockpick).isTheft)
    }

    // MARK: - Moves

    @Test func aMoveThatKeepsNoOwnershipClearsTheOwners() throws {
        let harness = try Self.harness()
        let chest = InventoryHolder(key: .generated(9), owner: .generated)
        try harness.inventory.add(Fixture.lockpick, count: 1, to: .player, copies: [Self.owned()])
        #expect(harness.inventory.stolenCount(of: Fixture.lockpick, in: .player) == 1)
        try harness.inventory.transfer(
            Fixture.lockpick, count: 1, from: .player, to: chest, owners: .cleared
        )
        #expect(harness.inventory.copies(of: Fixture.lockpick, in: chest) == [.plain])
        #expect(harness.inventory.stolenCount(of: Fixture.lockpick, in: chest) == 0)
    }

    @Test func stolenGoldGetsNoOwner() throws {
        let harness = try Self.harness()
        let pocket = InventoryHolder(key: .generated(9), owner: .generated)
        try harness.inventory.add(Fixture.gold, count: 5, to: pocket)
        let thief = ItemMoveOwners.stolen(from: ItemOwner(form: Self.shopkeeper, rank: nil))
        try harness.inventory.transfer(
            Fixture.gold, count: 5, from: pocket, to: .player, owners: thief
        )
        #expect(harness.stolen(Fixture.gold) == 0)
        let marked = harness.inventory.copies(of: Fixture.gold, in: .player).filter { !$0.isPlain }
        #expect(marked.isEmpty)
    }

    @Test func thePlayersOwnCopyLosesItsMarkInThePlayersInventory() throws {
        let harness = try Self.harness()
        let chest = InventoryHolder(key: .generated(9), owner: .generated)
        var copy = ItemCopy.plain
        copy.owner = ItemOwner(form: FormID(7), rank: nil)
        try harness.inventory.add(Fixture.lockpick, count: 1, to: chest, copies: [copy])
        try harness.inventory.transfer(Fixture.lockpick, count: 1, from: chest, to: .player)
        #expect(harness.inventory.copies(of: Fixture.lockpick, in: .player) == [.plain])
    }

    /// Three clean and two stolen parts: a recipe takes the clean ones, then a stolen one.
    @Test func aRecipeUsesUpPlainCopiesFirst() throws {
        for (used, stolenLeft) in [(Int32(3), Int32(2)), (4, 1), (5, 0)] {
            let harness = try Self.harness()
            try harness.inventory.add(
                Fixture.lockpick, count: 5, to: .player,
                copies: [Self.owned(), .plain, .plain, Self.owned(), .plain]
            )
            try harness.inventory.apply(
                removing: [InventoryStack(item: Fixture.lockpick, count: used)],
                adding: [InventoryStack(item: Fixture.sword, count: 1)],
                on: .player, usingUp: true
            )
            #expect(harness.stolen(Fixture.lockpick) == stolenLeft)
            #expect(harness.inventory.count(of: Fixture.lockpick, in: .player) == 5 - used)
            #expect(harness.stolen(Fixture.sword) == 0, "the made item is clean")
        }
    }

    /// The best copy is the worn one. It goes only when no other copy is left.
    @Test(arguments: [false, true])
    func aRecipeSkipsAWornCopyWhileOthersAreLeft(paired: Bool) throws {
        let harness = try Self.harness()
        try harness.inventory.add(
            Fixture.sword, count: 3, to: .player, copies: [.plain, Self.owned(), .plain]
        )
        harness.inventory.setEquipped(
            [Fixture.sword],
            leftHand: paired ? LeftHandHold(item: Fixture.sword, paired: true) : nil,
            on: .player
        )
        let one = [InventoryStack(item: Fixture.sword, count: 1)]
        let worn = harness.inventory.copies(of: Fixture.sword, in: .player)
            .prefix(paired ? 2 : 1).map(\.unchosen)
        for _ in 0 ..< (paired ? 1 : 2) {
            try harness.inventory.apply(removing: one, adding: [], on: .player, usingUp: true)
        }
        #expect(harness.inventory.copies(of: Fixture.sword, in: .player) == worn)
        try harness.inventory.apply(removing: one, adding: [], on: .player, usingUp: true)
        #expect(harness.inventory.count(of: Fixture.sword, in: .player) == Int32(worn.count - 1))
    }

    @Test func anArrestSeizesTheOwnedCopies() throws {
        let harness = try Self.harness()
        let evidence = InventoryHolder(key: .generated(9), owner: .generated)
        try harness.inventory.add(
            Fixture.sword, count: 2, to: .player, copies: [.plain, Self.owned(level: 2)]
        )
        let taken = try harness.inventory.confiscateStolen(from: .player, to: evidence)
        #expect(taken == [InventoryStack(item: Fixture.sword, count: 1, stolen: true)])
        #expect(harness.inventory.copies(of: Fixture.sword, in: evidence) == [Self.owned(level: 2)])
        #expect(harness.inventory.copies(of: Fixture.sword, in: .player) == [.plain])
        #expect(harness.inventory.clearStolen(Fixture.sword, count: 1, in: evidence) == 1)
        #expect(harness.inventory.copies(of: Fixture.sword, in: evidence) == [ItemCopy(level: 2)])
    }

    // MARK: - Drops

    @Test func aTrespasserOwnsWhatItDrops() throws {
        let harness = try Self.harness()
        harness.crime.trespassers = [.player]
        try harness.inventory.add(Fixture.lockpick, count: 1, to: .player)
        let key = try harness.runtime.drop(Fixture.lockpick, at: Self.place)
        let copies = harness.runtime.store.component(ItemCopyState.self, for: key)
        #expect(copies?.copies(of: Fixture.lockpick, held: 1).first?.owner?.form == FormID(7))
    }

    /// The first drop of a plain item makes a new reference, and the next one keeps it.
    @Test func aDroppedReferenceComesBack() throws {
        let harness = try Self.harness()
        _ = try harness.runtime.addReference(Self.loose, to: .player)
        let first = try harness.runtime.drop(Fixture.lockpick, count: 3, at: Self.place)
        #expect(first != Self.loose)
        _ = try harness.runtime.addReference(first, to: .player)
        #expect(try harness.runtime.drop(Fixture.lockpick, count: 3, at: Self.place) == first)
        _ = try harness.runtime.addReference(first, to: .player)
        #expect(try harness.runtime.drop(Fixture.lockpick, count: 2, at: Self.place) != first)
    }

    @Test func aPersistentPlacementComesBackAtTheNewPlace() throws {
        let record = ESMFixture.record(
            "REFR", formID: Items.looseItem.rawValue,
            data: ESMFixture.field("NAME", ESMFixture.u32(Fixture.sword.rawValue))
                + ESMFixture.field("XHLP", ESMFixture.u32(Float(1.2).bitPattern))
                + ESMFixture.field("DATA", Data(count: 24))
        )
        let entry = try RuntimeReferenceEntry(
            key: Self.loose, formID: Items.looseItem, isPersistent: true,
            record: .reference(PlacedReference(record: ESMFixture.parseRecord(record)))
        )
        let harness = try Self.harness([entry])
        _ = try harness.runtime.addReference(Self.loose, to: .player)
        #expect(harness.inventory.temperLevel(of: Fixture.sword, in: .player) == 2)

        #expect(try harness.runtime.drop(Fixture.sword, at: Self.place) == Self.loose)
        let store = harness.runtime.store
        #expect(store.component(ReferenceDeletionState.self, for: Self.loose) == nil)
        #expect(store.component(ReferenceTransformOverride.self, for: Self.loose)?.position
            == SIMD3(1, 2, 3))
        #expect(store.component(ReferenceRelocation.self, for: Self.loose)?.location == Items.cell)
        #expect(store.component(ItemCopyState.self, for: Self.loose)?.levels
            == [Fixture.sword.rawValue: [2]])
    }

    // MARK: - Harvests

    @Test func anOwnedPlantIsATheft() throws {
        let harness = try Self.harness(
            [Items.entry(formID: HarvestTests.plant, base: HarvestTests.floraBase)], owned: true
        )
        try harness.runtime.harvest(
            HarvestTests.flora(HarvestTests.plant, produce: Fixture.lockpick),
            at: HarvestTests.moment, count: 2
        )
        #expect(harness.crime.thefts == [InventoryStack(item: Fixture.lockpick, count: 2)])
        #expect(harness.stolen(Fixture.lockpick) == 2)
    }

    /// One report for each item, and no mark.
    @Test func aLeveledHarvestIsATheftForEachItem() throws {
        let harness = try Self.harness(
            [Items.entry(formID: HarvestTests.leveledPlant, base: HarvestTests.floraBase)],
            owned: true
        )
        let outcome = try harness.runtime.harvest(
            HarvestTests.flora(HarvestTests.leveledPlant, produce: Fixture.singlePickList),
            at: HarvestTests.moment, count: 2
        )
        let items = outcome.granted.reduce(0) { $0 + Int($1.count) }
        #expect(items > 0 && harness.crime.thefts.count == items)
        #expect(outcome.granted.allSatisfy { harness.stolen($0.item) == 0 })
    }

    @Test func aConditionIsATemperLevel() {
        #expect(Tempering.level(condition: 1) == 0)
        #expect(Tempering.level(condition: 0.4) == 0)
        #expect(Tempering.level(condition: 1.1) == 1)
        #expect(Tempering.level(condition: 1.6) == 6)
        #expect(Tempering.level(condition: .nan) == 0)
    }
}
