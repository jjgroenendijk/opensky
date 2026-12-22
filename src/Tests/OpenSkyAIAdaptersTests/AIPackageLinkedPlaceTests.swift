// A "near linked reference" package location of a loaded actor: the reference the actor
// links to with the location's keyword. Synthetic records only.

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct AIPackageLinkedPlaceTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private static let actor = PackageRuntimeFixture.key(0x20)
    private static let keyword: UInt32 = 0x50
    private static let post: UInt32 = 0x30
    private static let shop: UInt32 = 0x31

    init() throws {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.formIDResolver = FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        host.fakeScripts.bridge = bridge
        adapter = AIWorldAdapter(game: host, stage: nil)
        // The one entry answers for the actor and for what it links to.
        host.fakeStreamer.referenceEntryKeyResult = try Self.linkedActor()
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(
            position: SIMD3(100, 0, 0)
        )
    }

    /// An ACHR with one link by keyword and one without.
    private static func linkedActor() throws -> RuntimeReferenceEntry {
        let links = ESMFixture.field(
            "XLKR",
            PackageRuntimeFixture.formIDData(keyword) + PackageRuntimeFixture.formIDData(post)
        ) + ESMFixture.field("XLKR", PackageRuntimeFixture.formIDData(shop))
        var idleTime = Data()
        idleTime.appendFloat32(4)
        let record = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: 0x20,
            data: PackageRuntimeFixture.formIDField("NAME", 0x600)
                + ESMFixture.field("DATA", Data(count: 24))
                + ESMFixture.field("XPRD", idleTime) + links
        )))
        return RuntimeReferenceEntry(
            key: actor, formID: FormID(0x20), isPersistent: true, record: .actor(record)
        )
    }

    @Test func thePlaceIsAroundTheReferenceLinkedByTheKeyword() throws {
        let places = adapter.packageMoves.places
        let location = Package.Location(rawKind: 6, value: Self.keyword, radius: 256)
        let place = try #require(places.packagePlace(
            of: location, actor: Self.actor, aliasQuest: nil
        ))
        #expect(place.point == SIMD3(100, 0, 0))
        #expect(place.radius == 256)
        #expect(place.reference == PackagePlaceReference(
            key: PackageRuntimeFixture.key(Self.post), kind: .actor
        ))
        #expect(host.fakeStreamer.actors
            .npcTransformCalls == [PackageRuntimeFixture.key(Self.post)])
    }

    @Test func theKeywordPicksTheLink() {
        let places = adapter.packageMoves.places
        #expect(places.linkedReference(of: Self.actor, keyword: Self.keyword)
            == PackageRuntimeFixture.key(Self.post))
        #expect(places.linkedReference(of: Self.actor, keyword: 0)
            == PackageRuntimeFixture.key(Self.shop))
        #expect(places.linkedReference(of: Self.actor, keyword: 0x51) == nil)
    }

    /// The chain follows the link without a keyword after the idle time (`XPRD`).
    @Test func theNextPlaceOfAChainIsTheReferenceLinkedWithoutAKeyword() {
        #expect(adapter.worlds.packageNextPlace(after: Self.actor) == nil)
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [])
        )
        #expect(adapter.worlds.packageNextPlace(after: Self.actor) == PackagePlaceStep(
            reference: PackagePlaceReference(
                key: PackageRuntimeFixture.key(Self.shop), kind: .actor
            ),
            point: SIMD3(100, 0, 0), seconds: 4
        ))
    }

    @Test func withoutTheLinkThereIsNoPlace() {
        let location = Package.Location(rawKind: 6, value: 0x51, radius: 256)
        #expect(adapter.packageMoves.places
            .packagePlace(of: location, actor: Self.actor, aliasQuest: nil) == nil)
        #expect(!adapter.worlds.isWithin(location, actor: Self.actor))
    }
}
