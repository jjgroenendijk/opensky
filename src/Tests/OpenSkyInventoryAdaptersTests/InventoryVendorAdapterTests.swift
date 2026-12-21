// The vendor part reads a merchant's place, owner, and restock state from the session.

import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryAdapters
import OpenSkyInventoryInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct InventoryVendorAdapterTests {
    private let host = InventoryHost()
    private var adapter: InventoryWorldAdapter {
        InventoryWorldAdapter(game: host)
    }

    private static let key = InventoryAdapterFixture.key
    private static let base = FormID(InventoryAdapterFixture.baseID)

    @Test func theOwnerFollowsThePlacedRecord() throws {
        #expect(adapter.placedOwner(of: Self.key) == nil)
        host.fakeStreamer.referenceEntryKeyResult = try InventoryAdapterFixture.actorEntry()
        #expect(adapter.placedOwner(of: Self.key) == .actor(base: Self.base))
        host.fakeStreamer.referenceEntryKeyResult = try InventoryAdapterFixture.referenceEntry()
        #expect(adapter.placedOwner(of: Self.key) == .container(base: Self.base))
    }

    @Test func membershipsAndCellsComeFromTheirPorts() {
        host.fakeStreamer.cellLocationResult = .interior(FormID(0x40))
        #expect(adapter.factionMemberships(of: Self.key) == nil)
        #expect(adapter.cellLocation(of: Self.key) == .interior(FormID(0x40)))
        #expect(host.fakeFactions.membershipsCalls == [Self.key])
    }

    @Test func aMerchantStandsWhereThePluginPlacedIt() throws {
        #expect(adapter.vendorPlaceFacts(of: Self.key, for: .nearSelf) == nil)
        host.fakeStreamer.referenceEntryKeyResult = try InventoryAdapterFixture.actorEntry()
        host.fakeStreamer.cellLocationResult = .interior(FormID(0x40))
        let records = FakeWorldRecords()
        records.factionStore = FactionStore(plugins: [])
        records.magicItemPluginName = "Base.esm"
        host.worldRecords = records
        let near = try #require(adapter.vendorPlaceFacts(of: Self.key, for: .nearEditorLocation))
        #expect(near.position == .zero)
        #expect(near.target == .zero)
        #expect(near.cell == nil)
        let reference = adapter.vendorPlaceFacts(of: Self.key, for: .nearReference(Self.key))
        #expect(reference?.target == .zero)
        let linked = adapter.vendorPlaceFacts(of: Self.key, for: .linkedReference(keyword: nil))
        #expect(linked?.target == nil)
        let other = adapter.vendorPlaceFacts(of: Self.key, for: .nearPackageStart)
        #expect(other?.target == nil)
    }

    @Test func aPackageStartNeedsTheMerchantInItsCell() throws {
        host.fakeStreamer.referenceEntryKeyResult = try InventoryAdapterFixture.actorEntry()
        host.fakeStreamer.cellLocationResult = .interior(FormID(0x40))
        host.fakePackages.packageStartResult = PackageStart(
            package: FormID(0x100), position: SIMD3(5, 6, 7), space: .interior(FormID(0x40))
        )
        let near = adapter.vendorPlaceFacts(of: Self.key, for: .nearPackageStart)
        #expect(near?.target == SIMD3(5, 6, 7))
        #expect(near?.sharesSpace == true)
        host.fakeStreamer.cellLocationResult = .interior(FormID(0x41))
        let away = adapter.vendorPlaceFacts(of: Self.key, for: .nearPackageStart)
        #expect(away?.sharesSpace == false)
    }

    @Test func theChoiceClockIsTheSceneClock() {
        host.fakeStoryWorld.sceneSeconds = 42
        #expect(adapter.unpausedSeconds == 42)
    }

    @Test func aMovedMerchantStandsWhereItMoved() throws {
        let moved = ReferenceTransformOverride(position: SIMD3(5, 6, 7), rotation: .zero)
        host.fakeStreamer.referenceEntryKeyResult = try InventoryAdapterFixture.actorEntry()
        host.fakeStreamer.actors.npcTransformResult = moved
        let facts = adapter.vendorPlaceFacts(of: Self.key, for: .nearSelf)
        #expect(facts?.position == SIMD3(5, 6, 7))
    }

    @Test func theRestockLedgerIsKeptOnThePlayer() {
        #expect(adapter.vendorRestockLedger == VendorRestockLedger())
        adapter.vendorRestockLedger = VendorRestockLedger()
        #expect(host.fakeWorldState.setCalls.map(\.key) == [.player])
        adapter.restockMerchantChest(Self.key)
        #expect(host.fakeWorldState.resetKindForCalls.map(\.kind) == [.inventory, .itemCopies])
    }

    @Test func thePlayerBypassesNothingWithoutActorValues() {
        #expect(adapter.playerVendorBypass == VendorBypass())
    }
}
