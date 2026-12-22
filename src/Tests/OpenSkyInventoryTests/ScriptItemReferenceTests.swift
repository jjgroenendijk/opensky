// `AddItem` and `RemoveItem` with a placed reference: the whole stack moves with its data.

import Foundation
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
struct ScriptItemReferenceTests {
    private typealias Fixture = InventoryBaselineFixture
    private typealias Items = WorldItemRuntimeTests

    private static let shopkeeper = ItemOwner(form: FormID(0x0000_3000), rank: nil)
    private static let loose = key(Items.looseItem)
    private static let chest = InventoryHolder(
        key: key(Items.chestReference), owner: .container(base: Fixture.chest), cell: Items.cell
    )

    private static func key(_ form: FormID) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: form.objectID)
    }

    private static func runtime(
        _ harness: Items.Harness, crime: FakeCopyCrime
    ) -> WorldItemRuntime {
        WorldItemRuntime(
            inventory: harness.runtime.inventory, references: harness.references, crime: crime
        )
    }

    /// Five arrows owned by a shopkeeper keep that owner in the chest.
    @Test func aWorldStackMovesWholeWithItsOwner() throws {
        let harness = try Items.standardHarness()
        let crime = FakeCopyCrime(owners: [Self.loose: Self.shopkeeper])
        let runtime = Self.runtime(harness, crime: crime)
        let before = runtime.inventory.count(of: Fixture.lockpick, in: Self.chest)

        let added = try runtime.addReference(Self.loose, to: Self.chest)

        #expect(added == [InventoryStack(item: Fixture.lockpick, count: 3)])
        #expect(runtime.inventory.count(of: Fixture.lockpick, in: Self.chest) == before + 3)
        let deleted = harness.store.component(ReferenceDeletionState.self, for: Self.loose)
        #expect(deleted?.isDeleted == true)
        let copy = try #require(runtime.inventory.stack(from: Self.loose, in: Self.chest.key))
        #expect(copy.0 == Fixture.lockpick)
        #expect(copy.1.owner == Self.shopkeeper)
        #expect(copy.1.reference == ItemReference(key: Self.loose, count: 3))
        #expect(crime.thefts.isEmpty)
    }

    @Test func aSecondAddOfTheSameReferenceAddsNothing() throws {
        let harness = try Items.standardHarness()
        _ = try harness.runtime.addReference(Self.loose, to: Self.chest)
        let count = harness.runtime.inventory.count(of: Fixture.lockpick, in: Self.chest)
        let again = try harness.runtime.addReference(Self.loose, to: Self.chest)
        #expect(again?.isEmpty == true)
        #expect(harness.runtime.inventory.count(of: Fixture.lockpick, in: Self.chest) == count)
    }

    /// What the player picked up can still be moved by its reference.
    @Test func aPickedUpReferenceLeavesTheInventoryItIsIn() throws {
        let harness = try Items.standardHarness()
        try harness.runtime.take(Items.interaction(
            reference: Items.looseItem, base: Fixture.lockpick, action: .take
        ))
        let moved = try harness.runtime.addReference(Self.loose, to: Self.chest)
        #expect(moved == [InventoryStack(item: Fixture.lockpick, count: 3)])
        #expect(harness.runtime.inventory.count(of: Fixture.lockpick, in: .player) == 0)
        #expect(harness.runtime.inventory.holder(of: Self.loose)?.key == Self.chest.key)
    }

    @Test func anOwnedItemIsStolenOnThePlayerAndThePlayersOwnIsNot() throws {
        let playersOwn = ItemOwner(form: FormID(7), rank: nil)
        for (owner, stolen) in [(Self.shopkeeper, true), (playersOwn, false)] {
            let harness = try Items.standardHarness()
            let crime = FakeCopyCrime(owners: [Self.loose: owner])
            let runtime = Self.runtime(harness, crime: crime)
            let added = try runtime.addReference(Self.loose, to: .player)
            #expect(added == [InventoryStack(item: Fixture.lockpick, count: 3)])
            #expect(crime.thefts.isEmpty)
            #expect(runtime.inventory.judgedInventory(of: .player)
                .stolenCount(of: Fixture.lockpick) == (stolen ? 3 : 0))
            let copy = try #require(runtime.inventory.stack(from: Self.loose, in: .player)?.1)
            #expect(copy.owner == (stolen ? owner : nil))
        }
    }

    /// The charge comes from the placed record, and an unloaded reference works too.
    @Test func anUnloadedReferenceBringsItsRecordsCharge() throws {
        let harness = try Items.standardHarness()
        let far = FormID(0x0000_0790)
        let record = ESMFixture.record(
            "REFR", formID: far.rawValue,
            data: ESMFixture.field("NAME", ESMFixture.u32(Fixture.sword.rawValue))
                + ESMFixture.field("XCHG", ESMFixture.u32(Float(120).bitPattern))
                + ESMFixture.field("DATA", Data(count: 24))
        )
        harness.references.pluginPlacements[Self.key(far)] = try PluginPlacement(
            entry: RuntimeReferenceEntry(
                key: Self.key(far), formID: far, isPersistent: false,
                record: .reference(PlacedReference(record: ESMFixture.parseRecord(record)))
            ),
            home: Items.cell
        )
        let added = try harness.runtime.addReference(Self.key(far), to: Self.chest)
        #expect(added == [InventoryStack(item: Fixture.sword, count: 1)])
        let copy = harness.runtime.inventory.stack(from: Self.key(far), in: Self.chest.key)?.1
        #expect(copy?.charge == 120)
    }

    /// A dropped stack is a reference made in play.
    @Test func aDroppedStackCanBeAdded() throws {
        let harness = try Items.standardHarness()
        _ = try harness.runtime.addReference(Self.loose, to: .player)
        let dropped = try harness.runtime.drop(
            Fixture.lockpick, count: 2, at: DropPlacement(location: Items.cell, position: .zero)
        )
        #expect(harness.runtime.inventory.holder(of: Self.loose) != nil)
        #expect(try harness.runtime.addReference(dropped, to: Self.chest)
            == [InventoryStack(item: Fixture.lockpick, count: 2)])
    }

    @Test func aReferenceThatIsNoItemOrIsGoneGivesNil() throws {
        let harness = try Items.standardHarness()
        #expect(try harness.runtime.addReference(Self.chest.key, to: .player) == nil)
        #expect(try harness.runtime.addReference(Self.key(FormID(0x999)), to: .player) == nil)
        _ = try harness.runtime.addReference(Self.loose, to: .player)
        try harness.runtime.inventory.remove(Fixture.lockpick, count: 3, from: .player)
        #expect(try harness.runtime.addReference(Self.loose, to: .player) == nil)
    }

    /// Only the stack that came from the reference goes, not the other lockpicks.
    @Test func removingAReferenceTakesOnlyItsStack() throws {
        let harness = try Items.standardHarness()
        let runtime = harness.runtime
        try runtime.inventory.add(Fixture.lockpick, count: 5, to: .player)
        _ = try runtime.addReference(Self.loose, to: .player)

        #expect(try runtime.moveReference(Self.loose, from: Self.chest, to: nil).isEmpty)
        #expect(try runtime.moveReference(Self.loose, from: .player, to: nil)
            == [InventoryStack(item: Fixture.lockpick, count: 3)])
        #expect(runtime.inventory.count(of: Fixture.lockpick, in: .player) == 5)
        #expect(runtime.inventory.stack(from: Self.loose, in: .player) == nil)
    }

    /// Owned gold keeps its owner in a chest and on the way to the player.
    @Test func goldKeepsItsOwnerInEveryMove() throws {
        let harness = try Items.harness(entries: [
            Items.entry(formID: Items.looseItem, base: Fixture.gold, count: 40),
            Items.entry(formID: Items.chestReference, base: Fixture.chest)
        ])
        let crime = FakeCopyCrime(owners: [Self.loose: Self.shopkeeper])
        let runtime = Self.runtime(harness, crime: crime)
        _ = try runtime.addReference(Self.loose, to: Self.chest)
        #expect(runtime.inventory.stack(from: Self.loose, in: Self.chest.key)?.1.owner
            == Self.shopkeeper)

        let moved = try runtime.moveReference(Self.loose, from: Self.chest, to: .player)
        #expect(moved == [InventoryStack(item: Fixture.gold, count: 40)])
        #expect(runtime.inventory.stack(from: Self.loose, in: .player)?.1.owner
            == Self.shopkeeper)
        #expect(runtime.inventory.stolenCount(of: Fixture.gold, in: .player) == 40)
    }

    /// A trade through a fence takes the owner off.
    @Test func launderedGoodsLoseTheirOwner() throws {
        let harness = try Items.standardHarness()
        let crime = FakeCopyCrime(owners: [Self.loose: Self.shopkeeper])
        let runtime = Self.runtime(harness, crime: crime)
        _ = try runtime.addReference(Self.loose, to: .player)
        try runtime.inventory.exchange(
            giving: (Fixture.lockpick, 3), taking: (Fixture.gold, 0),
            from: .player, to: Self.chest, laundering: true
        )
        let copy = runtime.inventory.stack(from: Self.loose, in: Self.chest.key)?.1
        #expect(copy != nil && copy?.owner == nil)
    }

    @Test func anOwnerReadsItsRankAndThePlayer() {
        #expect(ItemOwner(form: FormID(0x500), rank: 2).rank == 2)
        #expect(ItemOwner(form: FormID(0x500), rank: nil).data == .max)
        #expect(Self.shopkeeper.rank == nil && !Self.shopkeeper.isPlayer)
        #expect(ItemOwner(form: FormID(0x14), data: 0).isPlayer)
    }

    @Test func copiesThatDifferOnlyInTheirReferenceAreOneKind() {
        var first = ItemCopy(level: 2)
        first.reference = ItemReference(key: Self.loose, count: 1)
        var second = ItemCopy(level: 2)
        second.isChosen = true
        #expect(first != second)
        #expect(first.kind == second.kind)
        second.owner = Self.shopkeeper
        #expect(first.kind != second.kind)
        #expect(first.kind == second.unowned.kind)
    }
}
