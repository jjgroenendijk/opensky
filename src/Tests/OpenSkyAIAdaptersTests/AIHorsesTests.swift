// The test before an NPC gets on its horse (docs/skyrim/world/npc-riding.md#the-test).

import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct AIHorsesTests {
    private static let rider = PackageRuntimeFixture.key(0x20)
    private static let horse = PackageRuntimeFixture.key(0x21)

    private let host = AIHost()
    private let core = FakeVehicleCorePort()
    private let vehicles = FakeVehiclePort()
    private let adapter: AIWorldAdapter

    /// A rider whose record names the horse. Both stand on one spot of a cell.
    init() throws {
        adapter = AIWorldAdapter(game: host, stage: nil)
        host.fakeStreamer.placedRecords = try Self.records(
            link: PackageRuntimeFixture.formIDField("XHOR", 0x21)
        )
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.formIDResolver = FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        bridge.scriptedStateResult = ScriptedReferenceState()
        host.fakeScripts.bridge = bridge
        host.fakeStreamer.cellLocationResult = .interior(FormID(0x900))
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(position: .one)
        vehicles.core = core
        vehicles.seatResult = true
        host.fakeVehicleWorld.vehicles = vehicles
    }

    private static func records(link: Data) throws -> PlacedRecordLookup {
        let record = ESMFixture.record(
            "ACHR", formID: 0x20,
            data: PackageRuntimeFixture.formIDField("NAME", 0x600)
                + ESMFixture.field("DATA", Data(count: 24)) + link
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("ACHR", contents: record)
        )
        return PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", file)]))
    }

    @Test func aSavedRiderSitsOnlyOnAMountThatStillExists() throws {
        #expect(!adapter.worlds.seatPackageActor(Self.rider, onSaved: Self.horse))
        let bridge = try #require(host.fakeScripts.bridge)
        let rider = try #require(host.fakeStreamer.placedRecords?.entry(for: Self.rider))
        bridge.placementResult = ReferencePlacement(
            state: ReferenceState(baseline: rider), location: .interior(FormID(0x900))
        )
        #expect(adapter.worlds.seatPackageActor(Self.rider, onSaved: Self.horse))
        #expect(vehicles.seatCalls.map(\.horse) == [Self.horse])
    }

    @Test func aLoadedRiderWalksToThePlaceBesideItsHorse() {
        #expect(adapter.worlds.packageMountPlace(for: Self.rider, claimed: []) == nil, "no place")
        host.fakeVehicleWorld.boardingPlaceResult = ReferenceTransformOverride(
            position: SIMD3(5, 0, 0)
        )
        let place = PackageMountPlace(mount: Self.horse, point: SIMD3(5, 0, 0))
        #expect(adapter.worlds.packageMountPlace(for: Self.rider, claimed: []) == place)
        #expect(
            adapter.worlds.packageMountPlace(for: Self.rider, claimed: [Self.horse]) == nil,
            "somebody else gets on it"
        )
        adapter.worlds.boardPackageActor(Self.rider, at: place)
        #expect(host.fakeVehicleWorld.getOnCalls.map(\.place) == [SIMD3(5, 0, 0)])

        host.fakeVehicleWorld.isGettingOnResult = true
        #expect(adapter.worlds.packageRide(of: Self.rider) == .gettingReady)
        core.links = [Self.rider: VehicleLink(carrier: Self.horse, seat: .bone("SaddleBone"))]
        #expect(adapter.worlds.packageRide(of: Self.rider) == .gettingOn)

        core.links = [:]
        host.fakeStreamer.actors.npcTransformResult = nil
        #expect(adapter.worlds.packageMountPlace(for: Self.rider, claimed: []) == nil, "no body")
    }

    @Test func aRiderWithNoLinkTakesALoadedHorseItOwns() throws {
        host.fakeStreamer.placedRecords = try Self.records(link: Data())
        #expect(adapter.worlds.mountPackageActor(Self.rider, claimed: []) == nil, "none is loaded")
        let horses = adapter.worlds.horses
        func horse(claimed: Set<ReferenceKey> = []) -> ReferenceKey? {
            horses.ownHorse(of: Self.rider, among: [Self.rider, Self.horse], claimed: claimed)
        }
        #expect(horse() == nil, "it has another owner")
        host.fakeCrime.ownsResult = true
        #expect(horse() == Self.horse)
        #expect(host.fakeCrime.ownsCalls.last?.reference == Self.horse)
        #expect(horse(claimed: [Self.horse]) == nil)
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(horse() == Self.horse, "a dead horse still hides the others")
        core.mounts = [PackageRuntimeFixture.key(0x22): Self.horse]
        #expect(horse() == nil)
    }

    @Test func aFreeHorseCloseByIsMounted() {
        #expect(adapter.worlds.mountPackageActor(Self.rider, claimed: []) == Self.horse)
        #expect(vehicles.seatCalls.map(\.horse) == [Self.horse])
    }

    @Test func aHorseOfAnUnknownPlaceIsLeft() {
        host.fakeStreamer.cellLocationResult = nil
        #expect(adapter.worlds.mountPackageActor(Self.rider, claimed: []) == nil)
        #expect(vehicles.seatCalls.isEmpty)
    }

    @Test func aRiddenHorseIsLeft() {
        core.mounts = [PackageRuntimeFixture.key(0x22): Self.horse]
        #expect(adapter.worlds.mountPackageActor(Self.rider, claimed: []) == nil)
    }

    @Test func aDeadHorseIsLeft() {
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(adapter.worlds.mountPackageActor(Self.rider, claimed: []) == nil)
    }

    @Test func aDistanceOnlyCountsInOneSpace() {
        let tamriel = ActorWhereabouts(point: .zero, space: .worldspace("tamriel"))
        let city = ActorWhereabouts(point: SIMD3(0, 3, 4), space: .worldspace("city"))
        let keep = ActorWhereabouts(point: .zero, space: .interior(FormID(1)))
        let house = ActorWhereabouts(point: .zero, space: .interior(FormID(2)))
        #expect(tamriel.distance(to: city) { _, _ in true } == 5, "height counts")
        #expect(tamriel.distance(to: city) { _, _ in false } == nil)
        #expect(tamriel.distance(to: keep) { _, _ in true } == nil)
        #expect(keep.distance(to: house) { _, _ in true } == nil)
        #expect(keep.distance(to: keep) { _, _ in false } == 0)
    }
}
