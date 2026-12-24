// The owner a container entry, a leveled entry, or an actor's carried entry gives its items.
// See docs/skyrim/formats/leveled-lists.md#owner-data.

import Foundation
import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyInventory
import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct OwnedItemTests {
    private typealias Items = WorldItemRuntimeTests

    private static let cup = FormID(0x100)
    private static let plate = FormID(0x101)
    private static let mortar = FormID(0x102)
    private static let ownedList = FormID(0x200)
    private static let chestBase = FormID(0x300)
    private static let guardBase = FormID(0x400)
    private static let shopkeeper = ItemOwner(form: FormID(0x500), data: 0)
    private static let guild = ItemOwner(form: FormID(0x600), data: 2)
    private static let chest = InventoryHolder(
        key: .plugin(name: "skyrim.esm", objectID: 0x710),
        owner: .container(base: chestBase), cell: Items.cell
    )

    private static func owner(_ owner: ItemOwner) -> Data {
        ESMFixture.field(
            "COED", ESMFixture.u32(owner.form.rawValue, owner.data, Float(1).bitPattern)
        )
    }

    private static func entry(_ item: FormID, _ count: Int32, _ owner: ItemOwner? = nil) -> Data {
        ESMFixture.field("CNTO", InventoryFixture.cntoData(item: item.rawValue, count: count))
            + (owner.map(Self.owner) ?? Data())
    }

    private static func item(_ type: String, _ formID: FormID, _ extra: Data = Data()) -> Data {
        ESMFixture.record(type, formID: formID.rawValue, data: extra + ESMFixture.field(
            "DATA", InventoryFixture.valueWeightData(value: 5, weight: 1)
        ))
    }

    /// Two plain cups and one of the shopkeeper's; then the owned list twice, once with an
    /// owner on the container's own entry.
    private static func resolver() throws -> InventoryBaselineResolver {
        let list = ESMFixture.field("LVLF", Data([4]))
            + ESMFixture.field("LVLO", ESMFixture.u32(1, plate.rawValue, 1))
            + owner(guild)
        let contents = entry(cup, 2) + entry(cup, 1, shopkeeper)
            + entry(ownedList, 1) + entry(ownedList, 1, shopkeeper)
            + ESMFixture.field("DATA", Data([4, 0, 0, 0, 0]))
        let carried = ESMFixture.field("ACBS", Data(count: 24)) + entry(ownedList, 1)
        let apparatus = item("APPA", mortar, ESMFixture.field("QUAL", ESMFixture.u32(1)))
        let plugin = ESMFixture.tes4()
            + ESMFixture.topGroup("MISC", contents: item("MISC", cup) + item("MISC", plate))
            + ESMFixture.topGroup("APPA", contents: apparatus)
            + ESMFixture.topGroup("LVLI", contents: ESMFixture.record(
                "LVLI", formID: ownedList.rawValue, data: list
            ))
            + ESMFixture.topGroup("NPC_", contents: ESMFixture.record(
                "NPC_", formID: guardBase.rawValue, data: carried
            ))
            + ESMFixture.topGroup("CONT", contents: ESMFixture.record(
                "CONT", formID: chestBase.rawValue, data: contents
            ))
        return try InventoryBaselineResolver.build(from: ESMFile(data: plugin))
    }

    @MainActor
    private struct Harness {
        let runtime: WorldItemRuntime
        let crime: FakeCopyCrime
        let references: FakeWorldReferences

        var inventory: InventoryRuntime {
            runtime.inventory
        }
    }

    private static func harness() throws -> Harness {
        let crime = FakeCopyCrime(owners: [:])
        let references = FakeWorldReferences(
            entries: [Items.entry(formID: Items.chestReference, base: chestBase)], cell: Items.cell
        )
        let inventory = try InventoryRuntime(store: WorldStateStore(), baselines: resolver())
        return Harness(
            runtime: WorldItemRuntime(inventory: inventory, references: references, crime: crime),
            crime: crime, references: references
        )
    }

    /// The owner on the container's entry goes to all its leveled list gives. Otherwise the
    /// leveled entry's own owner stays.
    @Test func aContainersItemsTakeTheOwnerOfTheirEntry() throws {
        let inventory = try Self.harness().inventory
        let cups = inventory.copies(of: Self.cup, in: Self.chest).compactMap(\.owner)
        #expect(cups == [Self.shopkeeper])
        #expect(inventory.count(of: Self.cup, in: Self.chest) == 3)
        let plates = inventory.copies(of: Self.plate, in: Self.chest).compactMap(\.owner)
        #expect(Set(plates) == [Self.guild, Self.shopkeeper])
    }

    @Test func anActorsCarriedItemsHaveOwnersToo() throws {
        let baselines = try Self.resolver()
        let holder = InventoryHolder(
            key: .plugin(name: "skyrim.esm", objectID: 0x720), owner: .actor(base: Self.guardBase)
        )
        let state = baselines.baselineCopies(of: holder, frozen: nil)
        #expect(state.copies(of: Self.plate, held: 1).map(\.owner) == [Self.guild])
        #expect(baselines.baselineCopies(of: .player, frozen: nil).isEmpty)
        let made = InventoryHolder(key: .generated(1), owner: .generated)
        #expect(baselines.baselineCopies(of: made, frozen: nil).isEmpty)
    }

    /// The player may use this chest, so nothing in it is a theft. The mark stays on the cup,
    /// so it reads as stolen.
    @Test func anOwnedCopyInAFreeContainerIsNoTheft() throws {
        let harness = try Self.harness()
        let session = ContainerSession(runtime: harness.runtime, container: Self.chest)
        try session.take(Self.cup, count: 3)
        #expect(session.stolenStacks.isEmpty)
        #expect(session.reportTheft() == 0)
        #expect(harness.crime.containerThefts.isEmpty)
        #expect(harness.inventory.stolenCount(of: Self.cup, in: .player) == 1)
        #expect(harness.inventory.copies(of: Self.cup, in: .player).compactMap(\.owner)
            == [Self.shopkeeper])
        #expect(throws: InventoryError.self) { try session.take(Self.cup) }
    }

    /// Copies without an owner get the container's. The shopkeeper's cup keeps its own, and it
    /// adds nothing to the value of the theft.
    @Test func aTheftMarksTheCopiesThatHadNoOwner() throws {
        let harness = try Self.harness()
        harness.crime.placeOwner = .actor(.plugin(name: "skyrim.esm", objectID: 0x777))
        let session = ContainerSession(runtime: harness.runtime, container: Self.chest)
        try session.take(Self.cup, count: 3)
        let stolen = [StolenStack(item: Self.cup, count: 3, valuedCount: 2)]
        #expect(session.stolenStacks == stolen)
        #expect(harness.crime.containerThefts.isEmpty)
        session.close()
        session.close()
        #expect(harness.crime.containerThefts == [stolen], "one report")
        #expect(harness.inventory.stolenCount(of: Self.cup, in: .player) == 3)
        let owners = harness.inventory.copies(of: Self.cup, in: .player).compactMap(\.owner?.form)
        #expect(owners.sorted { $0.rawValue < $1.rawValue }
            == [Self.shopkeeper.form, FormID(0x777), FormID(0x777)])
    }

    private static func coordinator(_ harness: Harness) -> InventoryCoordinator {
        InventoryCoordinator(
            world: InventoryCoordinatorTests.FakeWorld(), lockWorld: FakeLockWorld(),
            data: InventorySessionData(items: harness.runtime)
        )
    }

    private static func request(
        _ transfer: ContainerTransfer, _ item: FormID
    ) -> ContainerTransferRequest {
        ContainerTransferRequest(transfer, item: item, name: "", container: chest, vendor: nil)
    }

    /// The owner is asked when the menu opens, and the put-back cup still counts.
    @Test func aContainerMenuReportsOneTheftWhenItCloses() throws {
        let harness = try Self.harness()
        let trade = Self.coordinator(harness).containerTrade
        harness.crime.placeOwner = .actor(.plugin(name: "skyrim.esm", objectID: 0x777))
        trade.visitBegan(on: Self.chest)
        harness.crime.placeOwner = nil
        _ = try trade.transfer(Self.request(.take, Self.cup))
        _ = try trade.transfer(Self.request(.take, Self.plate))
        _ = try trade.transfer(Self.request(.take, Self.cup))
        _ = try trade.transfer(Self.request(.store, Self.cup))
        #expect(harness.crime.containerThefts.isEmpty)
        trade.visitEnded()
        trade.visitEnded()
        #expect(harness.crime.containerThefts == [[
            StolenStack(item: Self.cup, count: 1),
            StolenStack(item: Self.plate, count: 1, valuedCount: 0),
            StolenStack(item: Self.cup, count: 1)
        ]])
    }

    /// Without an open menu each deal is its own visit.
    @Test func aTakeWithoutTheMenuIsReportedAtOnce() throws {
        let harness = try Self.harness()
        let trade = Self.coordinator(harness).containerTrade
        harness.crime.placeOwner = .actor(.plugin(name: "skyrim.esm", objectID: 0x777))
        _ = try trade.transfer(Self.request(.take, Self.cup))
        #expect(harness.crime.containerThefts.count == 1)
        _ = trade.takeAll(from: Self.chest)
        #expect(harness.crime.containerThefts.count == 2)
        #expect(throws: InventoryError.self) { try trade.transfer(Self.request(.take, Self.cup)) }
        #expect(harness.crime.containerThefts.count == 2)
    }

    /// An emptied chest does not get its owned copies back when plain items go in.
    @Test func anEmptiedContainerKeepsNoOldOwner() throws {
        let harness = try Self.harness()
        let session = ContainerSession(runtime: harness.runtime, container: Self.chest)
        try session.takeAll()
        try harness.inventory.add(Self.cup, count: 1, to: Self.chest)
        #expect(harness.inventory.copies(of: Self.cup, in: Self.chest).map(\.owner) == [nil])
    }

    @Test func aScriptedLeveledItemKeepsItsEntrysOwner() throws {
        let harness = try Self.harness()
        let added = try harness.runtime.addLeveledItem(Self.ownedList, count: 1, to: .player)
        #expect(added == [InventoryStack(item: Self.plate, count: 1)])
        #expect(harness.inventory.copies(of: Self.plate, in: .player).map(\.owner) == [Self.guild])
    }

    @Test func aShowOwnerContainerNamesItsOwner() throws {
        let harness = try Self.harness()
        let chest = Items.interaction(
            reference: Items.chestReference, base: Self.chestBase, action: .search
        )
        #expect(harness.runtime.shownOwner(of: chest) == nil)
        let owner = ReferenceOwner.faction(
            .plugin(name: "skyrim.esm", objectID: 0x600), requiredRank: 0
        )
        harness.crime.placeOwner = owner
        #expect(harness.runtime.shownOwner(of: chest) == owner)
    }

    /// The set quality is world state, so a save keeps it.
    @Test func aSetApparatusQualityIsWorldState() throws {
        let harness = try Self.harness()
        let coordinator = InventoryCoordinator(
            world: InventoryCoordinatorTests.FakeWorld(), lockWorld: FakeLockWorld(),
            data: InventorySessionData(items: harness.runtime)
        )
        let scripts = coordinator.scriptItems
        #expect(scripts.scriptApparatusQuality(of: Self.mortar) == 1)
        #expect(scripts.scriptSetApparatusQuality(4, of: Self.mortar))
        #expect(scripts.scriptApparatusQuality(of: Self.mortar) == 4)
        let state = harness.runtime.store.component(ApparatusQualityState.self, for: .player)
        #expect(state == ApparatusQualityState(values: [Self.mortar.rawValue: 4]))
    }
}
