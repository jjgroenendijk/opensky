// A "near linked reference" package location of a loaded actor: the reference the actor
// links to with the location's keyword. Synthetic records only.

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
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

    /// Only a persistent reference is in memory without its cell.
    @Test func aPersistentReferenceGivesAPointWithoutItsCell() throws {
        typealias Places = AIPackageMovesAdapter.Places
        func plugin(isPersistent: Bool) throws -> PluginPlacement {
            try PluginPlacement(
                entry: Self.marker(base: 0x34, isPersistent: isPersistent),
                home: .exterior(CellCoordinate(x: 9, y: 9)), worldspace: "Tamriel"
            )
        }
        let kept = try plugin(isPersistent: true)
        let standing = try #require(Places.unloaded(kept, now: nil))
        #expect(standing.point == Self.spot)
        #expect(standing.space == .worldspace("tamriel"))
        #expect(try Places.unloaded(plugin(isPersistent: false), now: nil) == nil)
        let moved = ReferencePlacement(
            state: ReferenceState(baseline: kept.entry), location: .interior(FormID(0x800))
        )
        #expect(Places.unloaded(kept, now: moved)?.space == .interior(FormID(0x800)))
    }

    /// A goal outside the actor's space is remembered, so the walk goes through doors.
    @Test func aGoalInAnotherSpaceNamesThatSpaceForTheWalk() {
        let places = adapter.packageMoves.places
        host.fakeStreamer.cellLocationResult = .interior(FormID(0x800))
        #expect(places.route(Self.actor, to: (Self.spot, .interior(FormID(0x800)))).space == nil)
        let points = adapter.packageMoves.cellPoints
        #expect(points.space(at: Self.spot, for: Self.actor) == nil)
        let house = SceneSpace.interior(FormID(0x900))
        #expect(places.route(Self.actor, to: (Self.spot, house)).space == house)
        #expect(points.space(at: Self.spot, for: Self.actor) == .interior(FormID(0x900)))
        points.worldspaces = WorldspaceTree(
            editorIDs: [FormID(0x3C): "Tamriel"], parents: [:]
        )
        let yard = Self.spot + SIMD3(500, 0, 0)
        _ = places.route(Self.actor, to: (yard, .worldspace("tamriel")))
        #expect(points.space(at: yard, for: Self.actor) == .world(FormID(0x3C)))
        #expect(
            points.space(at: Self.spot, for: Self.actor) == .interior(FormID(0x900)),
            "a second place of the package keeps the first one"
        )
    }

    /// An empty alias gives the actor's own place, and never a failure.
    @Test func anEmptyAliasIsThePlaceOfTheActor() throws {
        for kind: Int32 in [8, 9] {
            let location = Package.Location(rawKind: kind, value: 3, radius: 500)
            let place = try #require(adapter.packageMoves.places
                .packagePlace(of: location, actor: Self.actor, aliasQuest: FormID(0x90)))
            #expect(place.point == SIMD3(100, 0, 0))
            #expect(place.radius == 500)
            #expect(place.reference == nil)
        }
    }

    /// A location alias is near the marker of its location (`LCTN` `MNAM`).
    @Test func aLocationAliasIsNearTheMarkerOfItsLocation() throws {
        let record = ESMFixture.record(
            "LCTN", formID: 0x500,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Camp"))
                + PackageRuntimeFixture.formIDField("MNAM", Self.post)
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("LCTN", contents: record)
        )
        let records = FakeAIRecords()
        records.locationStore = LocationStore(plugins: [("Skyrim.esm", file)])
        host.aiRecords = records
        let quest = FormID(0x100)
        let quests = try QuestFixture.store(QuestFixture.record(
            formID: quest.rawValue,
            fields: QuestFixture.editorID("Camp") + QuestFixture.general(flags: 1)
        ))
        let state = QuestAliasState(fills: [], locationFills: [QuestLocationAliasFill(
            aliasID: 3, location: ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x500)
        )])
        let runtime = FakeQuestRuntimePort()
        runtime.aliasResolutionResult = try QuestAliasResolution(
            defaults: quests, tables: [#require(quests.key(for: quest)): state]
        )
        host.fakeScripts.bridge?.questRuntime = runtime
        let location = Package.Location(rawKind: 9, value: 3, radius: 2048)
        let place = try #require(adapter.packageMoves.places
            .packagePlace(of: location, actor: Self.actor, aliasQuest: quest))
        #expect(place.reference?.key == PackageRuntimeFixture.key(Self.post))
        #expect(place.radius == 2048)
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

    /// Only a heading marker gives the walk to it an end heading; a plain marker does not.
    @Test func aHeadingMarkerGivesTheWalkAnEndHeading() throws {
        let location = Package.Location(
            rawKind: 0, value: Self.shop, radius: 0
        )
        for (base, heading) in [(UInt32(0x34), Float?(0)), (0x3B, nil), (0x100, nil)] {
            host.fakeStreamer.referenceEntryKeyResult = try Self.marker(base: base)
            let place = try #require(adapter.packageMoves.places
                .packagePlace(of: location, actor: Self.actor, aliasQuest: nil))
            #expect(place.reference?.endHeading == heading)
        }
    }

    private static let spot = SIMD3<Float>(5, 6, 7)

    /// A REFR of `base` at `spot`.
    private static func marker(
        base: UInt32, isPersistent: Bool = true, flags: UInt32 = 0
    ) throws -> RuntimeReferenceEntry {
        var placement = Data()
        for value in [spot.x, spot.y, spot.z, 0, 0, 0] {
            placement.appendFloat32(value)
        }
        let record = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x31, flags: flags,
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

    @Test func theMovesReadTheFlightPhaseAndTheSkyMarkers() throws {
        let post = PackageRuntimeFixture.key(Self.post)
        #expect(adapter.worlds.packageActorFlightPhase(post) == .grounded)
        host.fakeDragonFlightWorld.flyingStates = [post: 3]
        #expect(adapter.worlds.packageActorFlightPhase(post) == .hovering)
        #expect(!adapter.worlds.packageIsSkyMarker(post))
        host.fakeStreamer.referenceEntryKeyResult = try Self.marker(
            base: 0x34, flags: PlacedReference.skyMarkerFlag
        )
        #expect(adapter.worlds.packageIsSkyMarker(post))
        #expect(adapter.worlds.packageFacing(of: post) == .pi / 2)
    }

    @Test func withoutTheLinkThereIsNoPlace() {
        let location = Package.Location(rawKind: 6, value: 0x51, radius: 256)
        #expect(adapter.packageMoves.places
            .packagePlace(of: location, actor: Self.actor, aliasQuest: nil) == nil)
        #expect(!adapter.worlds.isWithin(location, actor: Self.actor))
    }
}
