// Where an unloaded actor stands, whether a place is loaded, and which loaded door leads out
// of a house. Synthetic records only.

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

struct OffscreenRosterTests {
    private static let house = CellSceneLocation.interior(FormID(0x900))
    private static let square = CellSceneLocation.exterior(CellCoordinate(x: 40, y: -24))

    private static func resident() throws -> PluginPlacement {
        try PluginPlacement(
            entry: PackageRuntimeFixture.residentActor(0x500, base: 0x600), home: house
        )
    }

    @Test func anActorStandsWhereItsDeltasPutIt() throws {
        let plugin = try Self.resident()
        let home = try #require(Self.actor(plugin, delta: nil))
        #expect(home.base == FormID(0x600))
        #expect(home.place.location == Self.house)
        #expect(home.place.worldspace == nil)

        let moved = ReferenceStateDelta(components: [
            .relocation: ReferenceRelocation(location: Self.square, worldspace: "RiftenWorld")
                .erased,
            .transform: ReferenceTransformOverride(position: SIMD3(5, 6, 7)).erased
        ])
        let away = try #require(Self.actor(plugin, delta: moved))
        #expect(away.place.location == Self.square)
        #expect(away.place.worldspace == "RiftenWorld")
        #expect(away.place.point == SIMD3(5, 6, 7))

        let disabled = ReferenceStateDelta(components: [
            .enableState: ReferenceEnableState.disabled.erased
        ])
        #expect(Self.actor(plugin, delta: disabled) == nil)
    }

    private static func actor(
        _ plugin: PluginPlacement, delta: ReferenceStateDelta?,
        parent: RuntimeReferenceEntry? = nil, parentDelta: ReferenceStateDelta? = nil
    ) -> OffscreenActor? {
        let key = plugin.entry.key
        return OffscreenRoster.actor(
            key, plugin: plugin,
            enabling: EnableParentResolver(
                delta: { $0 == key ? delta : parentDelta },
                parent: { $0 == parent?.formID ? parent : nil }
            ),
            delta: delta
        )
    }

    @Test func anEnableParentDecidesForItsActor() throws {
        let parent = try PackageRuntimeFixture.residentActor(0x501, base: 0x600)
        let fields = PackageRuntimeFixture.formIDField("NAME", 0x600)
            + ESMFixture.field("DATA", Data(count: 24))
            + ESMFixture.field("XESP", PackageRuntimeFixture.formIDData(0x501) + Data(count: 4))
        let child = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x500, flags: 0x800, data: fields)
        ))
        let plugin = PluginPlacement(
            entry: RuntimeReferenceEntry(
                key: PackageRuntimeFixture.key(0x500), formID: FormID(0x500),
                isPersistent: true, record: .actor(child)
            ),
            home: Self.house
        )
        let disabled = ReferenceStateDelta(components: [
            .enableState: ReferenceEnableState.disabled.erased
        ])
        #expect(Self.actor(plugin, delta: nil) == nil, "without its parent, its own mark counts")
        #expect(Self.actor(plugin, delta: nil, parent: parent)?.place.location == Self.house)
        #expect(Self.actor(plugin, delta: nil, parent: parent, parentDelta: disabled) == nil)
    }

    @Test func aSpawnedActorStandsInItsCellUntilItMoves() throws {
        let spawn = Self.spawn
        let stood = try #require(OffscreenRoster.spawnedPlace(
            ReferenceStateDelta(components: [.spawn: spawn.erased])
        ))
        #expect(stood.location == Self.house)
        #expect(stood.point == SIMD3(1, 2, 3))

        let moved = try #require(OffscreenRoster.spawnedPlace(ReferenceStateDelta(components: [
            .spawn: spawn.erased,
            .relocation: ReferenceRelocation(location: Self.square, worldspace: "RiftenWorld")
                .erased,
            .transform: ReferenceTransformOverride(position: SIMD3(5, 6, 7)).erased
        ])))
        #expect(moved.location == Self.square)
        #expect(moved.worldspace == "RiftenWorld")
        #expect(moved.point == SIMD3(5, 6, 7))

        #expect(OffscreenRoster.spawnedPlace(ReferenceStateDelta(components: [
            .spawn: spawn.erased, .enableState: ReferenceEnableState.disabled.erased
        ])) == nil)
        #expect(OffscreenRoster.spawnedPlace(ReferenceStateDelta(components: [:])) == nil)
    }

    @MainActor
    @Test func onlyAnActorOfALoadedStaleCellAwaitsItsRebuild() {
        let host = AIHost()
        let worlds = AIWorldAdapter(game: host, stage: nil).worlds
        let actor = ReferenceKey.generated(7)
        host.fakeStreamer.awaitsRebuildResult = true
        #expect(!worlds.packageActorAwaitsRebuild(actor), "it has no place")

        host.fakeWorldState.deltaResult = ReferenceStateDelta(
            components: [.spawn: Self.spawn.erased]
        )
        #expect(!worlds.packageActorAwaitsRebuild(actor), "its cell is not loaded")
        host.fakeStreamer.residentCellLocations = [Self.house]
        #expect(worlds.packageActorAwaitsRebuild(actor))
        #expect(host.fakeStreamer.awaitsRebuildCalls == [Self.house])
        host.fakeStreamer.awaitsRebuildResult = false
        #expect(!worlds.packageActorAwaitsRebuild(actor))
    }

    private static var spawn: ReferenceSpawnState {
        ReferenceSpawnState(
            base: FormID(0x600), location: house,
            placement: PlacedReference.Placement(position: SIMD3(1, 2, 3), rotation: .zero)
        )
    }

    @Test func theRosterListsEachPersistentActorOnce() throws {
        let door = try #require(Self.door(leadingTo: 0x901).placedReference)
        let guardOne = PackageRuntimeFixture.key(0x500)
        let guardTwo = PackageRuntimeFixture.key(0x501)
        let listed = PackageRuntimeFixture.key(0x502)
        let base = PackageRuntimeFixture.key(0x600)
        let placements = try [0x501, 0x500].map { id in
            let actor = try #require(
                PackageRuntimeFixture.residentActor(UInt32(id), base: 0x600).placedActor
            )
            return PersistentPlacement(
                key: PackageRuntimeFixture.key(UInt32(id)), formID: actor.formID,
                record: .actor(actor), actorBase: base
            )
        } + [PersistentPlacement(
            key: PackageRuntimeFixture.key(0x700), formID: door.formID,
            record: .reference(door), actorBase: nil
        )]
        let keys = OffscreenRoster.keys(
            placements: placements, unique: [base: listed, .player: .player]
        )
        #expect(keys == [guardOne, guardTwo, listed])
    }

    @Test func aPlacedObjectIsNoActor() throws {
        let door = try Self.door(leadingTo: 0x901)
        let plugin = PluginPlacement(entry: door, home: Self.square, worldspace: "RiftenWorld")
        #expect(Self.actor(plugin, delta: nil) == nil)
        let place = OffscreenRoster.editorPlace(of: plugin, radius: 300)
        #expect(place.radius == 300)
        #expect(place.worldspace == "RiftenWorld")
    }

    @Test func anExteriorIsLoadedOnlyInTheResidentWorldspace() {
        let stall = OffscreenPlace(location: Self.square, worldspace: "RiftenWorld", point: .zero)
        let resident: Set<CellSceneLocation> = [Self.square, Self.house]
        #expect(OffscreenRoster.isLoaded(stall, resident: resident, worldspace: "riftenworld"))
        #expect(!OffscreenRoster.isLoaded(stall, resident: resident, worldspace: "Tamriel"))
        #expect(!OffscreenRoster.isLoaded(stall, resident: resident, worldspace: nil))
        #expect(!OffscreenRoster.isLoaded(stall, resident: [], worldspace: "RiftenWorld"))
        let room = OffscreenPlace(location: Self.house, worldspace: nil, point: .zero)
        #expect(OffscreenRoster.isLoaded(room, resident: resident, worldspace: nil))
    }

    /// A load door REFR whose `XTEL` names the door on the other side.
    private static func door(leadingTo inside: UInt32) throws -> RuntimeReferenceEntry {
        var xtel = Data()
        xtel.appendUInt32(inside)
        for _ in 0 ..< 6 {
            xtel.appendFloat32(0)
        }
        xtel.appendUInt32(0)
        let fields = ESMFixture.field("NAME", PackageRuntimeFixture.formIDData(0x800))
            + ESMFixture.field("DATA", Data(count: 24)) + ESMFixture.field("XTEL", xtel)
        let reference = try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: inside + 0x100, data: fields)
        ))
        return RuntimeReferenceEntry(
            key: PackageRuntimeFixture.key(inside + 0x100), formID: FormID(inside + 0x100),
            isPersistent: true, record: .reference(reference)
        )
    }
}
