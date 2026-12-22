// A "near linked reference" package location of a loaded actor: the reference the actor
// links to with the location's keyword. Synthetic records only.

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyFormatsCore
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

    /// The player has no position without a session, and no plugin places it either.
    @Test func aLinkedReferenceWithoutAPositionGivesNoPlace() throws {
        host.fakeStreamer.referenceEntryKeyResult = try Self.linkedActor(post: 0x14)
        let location = Package.Location(rawKind: 6, value: Self.keyword, radius: 256)
        #expect(adapter.packageMoves.places
            .packagePlace(of: location, actor: Self.actor, aliasQuest: nil) == nil)
    }

    /// Only a persistent reference is in memory without its cell, and only one in the
    /// actor's own space counts.
    @Test func aPersistentReferenceInTheActorsSpaceGivesAPointWithoutItsCell() throws {
        typealias Places = AIPackageMovesAdapter.Places
        func plugin(isPersistent: Bool) throws -> PluginPlacement {
            try PluginPlacement(
                entry: Self.marker(base: 0x34, isPersistent: isPersistent),
                home: .exterior(CellCoordinate(x: 9, y: 9)), worldspace: "Tamriel"
            )
        }
        let kept = try plugin(isPersistent: true)
        #expect(Places.persistentPoint(of: kept, from: .worldspace("tamriel")) == Self.spot)
        #expect(Places.persistentPoint(of: kept, from: .interior(FormID(0x800))) == nil)
        #expect(Places.persistentPoint(of: kept, from: nil) == nil)
        let temporary = try plugin(isPersistent: false)
        #expect(Places.persistentPoint(of: temporary, from: .worldspace("tamriel")) == nil)
    }

    @Test func aReferencesKindComesFromItsRecord() throws {
        let worlds = adapter.worlds
        #expect(worlds.packageReferenceKind(.player) == .actor)
        #expect(worlds.packageReferenceKind(Self.actor) == .actor)
        host.fakeStreamer.referenceEntryKeyResult = try Self.marker(base: 0x34)
        #expect(worlds.packageReferenceKind(Self.actor) == .marker)
        host.fakeStreamer.referenceEntryKeyResult = try Self.marker(base: 0x100)
        #expect(worlds.packageReferenceKind(Self.actor) == .other)
        host.fakeStreamer.referenceEntryKeyResult = nil
        #expect(worlds.packageReferenceKind(Self.actor) == .other)
    }

    private static let spot = SIMD3<Float>(5, 6, 7)

    /// A REFR of `base` at `spot`.
    private static func marker(
        base: UInt32, isPersistent: Bool = true
    ) throws -> RuntimeReferenceEntry {
        var placement = Data()
        for value in [spot.x, spot.y, spot.z, 0, 0, 0] {
            placement.appendFloat32(value)
        }
        let record = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x31,
            data: PackageRuntimeFixture.formIDField("NAME", base)
                + ESMFixture.field("DATA", placement)
        )))
        return RuntimeReferenceEntry(
            key: PackageRuntimeFixture.key(shop), formID: FormID(shop),
            isPersistent: isPersistent, record: .reference(record)
        )
    }

    /// An ACHR with one link by keyword and one without.
    private static func linkedActor(post: UInt32 = post) throws -> RuntimeReferenceEntry {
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
