// What a Find sees in containers, on actors, and in the actor's own inventory, and how an
// Acquire takes it (docs/skyrim/ai/find-procedure.md).

import Foundation
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIPackageHolderFindTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let other = PackageRuntimeFixture.key(0x501)
    private static let barrel = PackageRuntimeFixture.key(0x502)
    private static let stew = FormID(0x41)
    private static let food = Package.Target(rawKind: 2, value: 15, countOrDistance: 0)

    private let host = AIHost()
    private let runtime = FakeWorldItemRuntimePort()
    private let adapter: AIWorldAdapter

    init() throws {
        runtime.inventory.baselinesValue = try InventoryBaselineResolver.build(from: Self.plugin())
        runtime.inventory.inventoryResult = ReferenceInventoryState(
            stacks: [InventoryStack(item: Self.stew, count: 5)], equipped: [Self.stew]
        )
        runtime.inventory.hasRuntimeInventoryResult = true
        host.fakeInventory.runtime = runtime
        host.fakeCrime.crimeActorResult = CrimeActor()
        host.fakeStreamer.placedRecords = try PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", Self.plugin())])
        )
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    private static func plugin() throws -> ESMFile {
        let stew = ESMFixture.record(
            "ALCH", formID: Self.stew.rawValue,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Stew"))
                + ESMFixture.field("ENIT", InventoryFixture.enitData(value: 1, flags: 2))
        )
        let barrel = ESMFixture.record("CONT", formID: 0x70, data: Data())
        let supplies = ESMFixture.record(
            "CONT", formID: 0x73, data: ESMFixture.field(
                "CNTO", InventoryFixture.cntoData(item: 0x80, count: 1)
            )
        )
        let list = ESMFixture.record("LVLI", formID: 0x80, data: Data())
        let light = ESMFixture.record(
            "LIGH", formID: 0x71, data: ESMFixture.field("DATA", Data(count: 48))
        )
        let book = ESMFixture.record(
            "BOOK", formID: 0x72,
            data: ESMFixture.field("DATA", Data([2]) + Data(count: 15))
        )
        return try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("ALCH", contents: stew)
                + ESMFixture.topGroup("CONT", contents: barrel + supplies)
                + ESMFixture.topGroup("LVLI", contents: list)
                + ESMFixture.topGroup("LIGH", contents: light)
                + ESMFixture.topGroup("BOOK", contents: book)
        )
    }

    private func place(
        _ entry: RuntimeReferenceEntry, holds owner: InventoryOwner
    ) throws {
        host.fakeStreamer.residents.residentReferenceIndexResult = try RuntimeReferenceIndex(
            entries: [PackageRuntimeFixture.residentActor(0x500, base: 0x600), entry]
        )
        host.fakeStreamer.residents.inventoryHolderResult = InventoryHolder(
            key: entry.key, owner: owner
        )
    }

    private static func placed(base: UInt32) throws -> RuntimeReferenceEntry {
        let fields = ESMFixture.field("NAME", FormListFixture.uint32(base))
            + ESMFixture.field("DATA", Data(count: 24))
        let record = try ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: 0x502, data: fields)
        )
        return try RuntimeReferenceEntry(
            key: barrel, formID: FormID(0x502), isPersistent: false,
            record: .reference(PlacedReference(record: record))
        )
    }

    private func find(
        _ selector: Package.Target = food, own: Bool = false
    ) -> [PackageFind] {
        let result = adapter.worlds.packageAction(
            .find(selector, center: .zero, radius: 500, searchesOwnInventory: own),
            actor: Self.actor
        )
        guard case let .found(finds) = result else { return [] }
        return finds
    }

    private func entry(_ holder: ReferenceKey, _ place: PackageFind.Place) -> PackageFind {
        PackageFind(reference: holder, item: Self.stew, count: 5, place: place)
    }

    @Test func aContainerGivesOneEntryForEachForm() throws {
        try place(Self.placed(base: 0x70), holds: .container(base: FormID(0x70)))
        #expect(find() == [entry(Self.barrel, .openHolder)])
        let named = Package.Target(rawKind: 1, value: 0x41, countOrDistance: 0)
        #expect(find(named) == [entry(Self.barrel, .openHolder)])
        #expect(find(own: true)
            == [entry(Self.actor, .ownInventory), entry(Self.barrel, .openHolder)])
        runtime.inventory.hasRuntimeInventoryResult = false
        #expect(find().isEmpty, "nobody has opened it, so it has no contents of its own")
    }

    /// A levelled item in the base list gives a container its contents when it loads.
    @Test func anUntouchedContainerWithALevelledItemIsSearched() throws {
        try place(Self.placed(base: 0x73), holds: .container(base: FormID(0x73)))
        runtime.inventory.hasRuntimeInventoryResult = false
        #expect(find() == [entry(Self.barrel, .openHolder)])
    }

    @Test func aMovedContainerCountsAtItsNewPlaceAndADisabledOneNever() throws {
        try place(Self.placed(base: 0x70), holds: .container(base: FormID(0x70)))
        var delta = ReferenceStateDelta()
        _ = delta.set(ReferenceTransformOverride(position: [600, 0, 0]).erased)
        host.fakeWorldState.deltaResult = delta
        #expect(find().isEmpty)
        _ = delta.set(ReferenceTransformOverride(position: [400, 0, 0]).erased)
        host.fakeWorldState.deltaResult = delta
        #expect(find().count == 1)
        _ = delta.set(ReferenceEnableState(isEnabled: false).erased)
        host.fakeWorldState.deltaResult = delta
        #expect(find().isEmpty)
    }

    @Test func aNamedReferenceIsFreeUnlessSomeoneElseOwnsIt() {
        #expect(adapter.worlds.packageFind(of: Self.barrel, actor: Self.actor)
            == PackageFind(reference: Self.barrel, place: .free))
        host.fakeCrime.crimeOwnerResult = .actor(PackageRuntimeFixture.key(0x700))
        #expect(adapter.worlds.packageFind(of: Self.barrel, actor: Self.actor)
            == PackageFind(reference: Self.barrel, place: .owned))
    }

    /// Only a faction the actor does not belong to closes a container.
    @Test func theOwnerFactionOfAContainerCounts() throws {
        try place(Self.placed(base: 0x70), holds: .container(base: FormID(0x70)))
        let owner = PackageRuntimeFixture.key(0x700)
        host.fakeCrime.crimeOwnerResult = .actor(owner)
        #expect(find().map(\.place) == [.openHolder])
        host.fakeCrime.crimeOwnerResult = .faction(owner, requiredRank: 0)
        #expect(find().map(\.place) == [.closedContainer])
    }

    @Test func whatAnActorHoldsDependsOnItsLifeAndClothes() throws {
        try place(
            PackageRuntimeFixture.residentActor(0x501, base: 0x601),
            holds: .actor(base: FormID(0x601))
        )
        #expect(find() == [entry(Self.other, .worn)])
        runtime.inventory.inventoryResult = ReferenceInventoryState(
            stacks: [InventoryStack(item: Self.stew, count: 5)]
        )
        #expect(find() == [entry(Self.other, .carried)])
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.other, feet: .zero, isDead: true
        )
        #expect(find() == [entry(Self.other, .openHolder)])
    }

    /// A light that cannot be carried and a book that cannot be taken are passed over.
    @Test(arguments: [(UInt32(7), UInt32(0x71)), (3, 0x72)])
    func thingsThatCannotBeTakenAreSkipped(type: UInt32, base: UInt32) throws {
        try place(Self.placed(base: base), holds: .generated)
        #expect(find(Package.Target(rawKind: 2, value: type, countOrDistance: 0)).isEmpty)
        let doors = Package.Target(rawKind: 2, value: 5, countOrDistance: 0)
        #expect(find(doors).isEmpty)
    }

    /// The whole count moves, also when it changed since the search.
    @Test func anItemMovesFromItsHolderToTheActor() {
        host.fakeInventoryWorld.runResult = true
        let items = FakeInventoryScriptItemsPort()
        host.fakeInventory.scriptItems = items
        items.scriptRemoveItemResult = InventoryResult(true)
        let take = PackageAction.take(entry(Self.barrel, .openHolder))
        #expect(adapter.worlds.packageAction(take, actor: Self.actor) == .failed)
        items.scriptItemCountResult = 4
        #expect(adapter.worlds.packageAction(take, actor: Self.actor) == .activated(count: 4))
        let call = items.scriptRemoveItemCalls.first
        #expect(call?.count == 4)
        #expect(call?.key == Self.barrel)
        #expect(call?.other == Self.actor)
    }
}
