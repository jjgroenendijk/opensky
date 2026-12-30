// The horses and the ridden dragon that come along when the player travels
// (docs/skyrim/world/mount-travel.md).

import Foundation
@testable import OpenSkyActorAdapters
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct MountTravelTests {
    private static let horse = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x22)
    private static let trip = MountTrip(
        position: SIMD3(10000, 20000, 300), heading: 0, worldspace: "Tamriel"
    )
    private let host = ActorHost()
    private let vehicles = FakeVehiclePort()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let mounts: MountWorldAdapter

    init() throws {
        vehicles.core = FakeVehicleCorePort()
        host.fakeVehicleWorld.vehicles = vehicles
        host.fakeScripts.bridge = bridge
        host.fakeActorGraphWorld.graphs = host.fakeActorGraphs
        host.fakeStreamer.worldspaceEditorID = "Tamriel"
        host.fakeCrime.ownershipVerdictResult = .unowned
        mounts = MountWorldAdapter(game: host, stage: nil)
        try place(in: "Tamriel")
    }

    /// Where the bridge says every reference stands.
    private func place(in worldspace: String) throws {
        var base = Data()
        base.appendUInt32(0x700)
        let reference = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x21,
            data: ESMFixture.field("NAME", base) + ESMFixture.field("DATA", Data(count: 24))
        )))
        var state = ReferenceState(baseline: RuntimeReferenceEntry(
            key: Self.horse, formID: FormID(0x21), isPersistent: true, record: .reference(reference)
        ))
        state.transform = ReferenceTransformOverride(
            position: SIMD3(5, 6, 7), rotation: SIMD3(0, 0, 2), scale: 1.5
        )
        bridge.placementResult = ReferencePlacement(
            state: state, location: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: worldspace
        )
    }

    /// The arrival cell belongs to a location with a horse marker.
    private func addHorseMarker() throws {
        let world = try CellSceneFixture().worldRecord(formID: 0x3C, editorID: "Tamriel")
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("WRLD", contents: world)
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Test.esm", plugin)])
        )
        host.fakeRuntimeStateWorld.locationResult = LocationStoreFixture.barrow
        let records = FakeActorRecords()
        records.locationStore = try LocationStoreFixture.store(keywords: [], horseMarker: 0x800)
        host.actorRecords = records
    }

    private var moved: [(key: ReferenceKey, transform: ReferenceTransformOverride)] {
        host.fakeWorldState.setCalls.compactMap { call in
            (call.component as? ReferenceTransformOverride).map { (call.key, $0) }
        }
    }

    @Test func theLastHorseOfAPlayerOnFootArrivesBesideThem() {
        vehicles.playersLastMount = Self.horse
        mounts.takeMountsAlong(on: Self.trip)
        #expect(moved.map(\.key) == [Self.horse])
        #expect(moved.map(\.transform.position) == [SIMD3(10128, 20000, 300)])
        #expect(moved.map(\.transform.scale) == [1.5])
        #expect(bridge.relocateKeyToWorldspaceCalls.count == 1)
        #expect(host.fakeStreamer.actors.placeMovedActorCalls.count == 1)
        #expect(mounts.waitingRide == nil)
    }

    @Test func aHorseGoesToTheMarkerOfTheLocation() throws {
        try addHorseMarker()
        vehicles.playersLastMount = Self.horse
        mounts.takeMountsAlong(on: Self.trip)
        #expect(moved.map(\.transform.position) == [SIMD3(5, 6, 7)])
        #expect(moved.map(\.transform.rotation.z) == [2])
    }

    @Test func aHorseOfSomebodyElseIsForgotten() {
        host.fakeCrime.ownershipVerdictResult = .forbidden(
            .actor(Self.other)
        )
        vehicles.playersLastMount = Self.horse
        mounts.takeMountsAlong(on: Self.trip)
        #expect(vehicles.resumeLastMountCalls == [nil])
    }

    /// A mount that never arrived does not replace the one the player rides now.
    @Test func theRideUnderThePlayerComesBeforeAWaitingOne() {
        mounts.waitingRide = SavedRide(carrier: .generated(9))
        #expect(mounts.savedRide()?.carrier == .generated(9))
        host.fakeMounts.savedRideResult = SavedRide(carrier: Self.horse)
        #expect(mounts.savedRide()?.carrier == Self.horse)
        mounts.takeMountsAlong(on: Self.trip)
        #expect(mounts.waitingRide?.carrier == Self.horse)
    }

    @Test func aRiddenHorseWaitsAtTheArrivalPoint() {
        host.fakeMounts.savedRideResult = SavedRide(carrier: Self.horse)
        host.fakeMounts.resetResult = Self.horse
        vehicles.playersLastMount = Self.horse
        mounts.takeMountsAlong(on: Self.trip)
        #expect(moved.map(\.transform.position) == [Self.trip.position])
        #expect(mounts.waitingRide?.carrier == Self.horse)
        #expect(host.fakeVehicleWorld.detachCalls == [.player])
        #expect(host.fakeActorGraphs.giveBackCalls == [Self.horse])

        // The horse is still loaded where the trip began.
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.horse, feet: .one)
        host.fakeVehicleWorld.vehicleHasBoneResult = true
        host.fakeMounts.resumeResult = []
        host.fakeStreamer.cellLocationResult = .exterior(CellCoordinate(x: 0, y: 0))
        mounts.advanceSavedRide()
        #expect(mounts.waitingRide != nil)
        host.fakeStreamer.cellLocationResult = .exterior(
            CellCoordinate(containing: Self.trip.position)
        )
        mounts.advanceSavedRide()
        #expect(mounts.waitingRide == nil && mounts.waitingArrival == nil)
        #expect(host.fakeMounts.resumeCalls.count == 1)
    }

    @Test func anotherWorldspaceTakesTheRiderOff() throws {
        host.fakeMounts.savedRideResult = SavedRide(carrier: Self.horse)
        try place(in: "Solstheim")
        vehicles.playersLastMount = Self.horse
        mounts.takeMountsAlong(on: Self.trip)
        #expect(mounts.waitingRide == nil && moved.isEmpty)
        #expect(host.fakeMounts.fallOffCallCount == 1)
    }

    /// From the map a flying dragon arrives 1,000 above; for a script it does not.
    @Test(arguments: [(true, Float(1300)), (false, 300)])
    func aFlyingDragonKeepsItsOrders(isFromMap: Bool, height: Float) {
        host.fakeMounts.savedRideResult = SavedRide(carrier: Self.horse, dragon: SavedRide.Dragon(
            flies: true, waitingOrder: .land, orbitMarker: .zero
        ))
        host.fakeMounts.resetResult = Self.horse
        var trip = Self.trip
        trip.isFromMap = isFromMap
        mounts.takeMountsAlong(on: trip)
        #expect(moved.map(\.transform.position.z) == [height])
        #expect(mounts.waitingRide?.dragon?.orbitMarker == trip.position)
        #expect(mounts.waitingRide?.dragon?.waitingOrder == .land)
    }

    @Test func anArrestSendsTheHorseToTheMarkerThePlayerLeaves() throws {
        try addHorseMarker()
        vehicles.playersLastMount = Self.horse
        mounts.leaveMountForArrest()
        #expect(moved.isEmpty, "the player is in no cell")
        host.fakeStreamer.currentCellLocation = .exterior(CellCoordinate(x: 0, y: 0))
        mounts.leaveMountForArrest()
        #expect(moved.map(\.transform.position) == [SIMD3(5, 6, 7)])
        #expect(host.fakeMounts.fallOffCallCount == 2)
    }

    @Test func onlyADragonInTheAirTravelsByTheMap() {
        let drive = FakePlayerMountDrivePort()
        let flight = FakeDragonFlightStatePort()
        drive.mount = Self.horse
        drive.flight = flight
        host.fakeMounts.drive = drive
        flight.phase = .grounded
        #expect(!mounts.canDragonTravel)
        flight.phase = .cruising
        #expect(mounts.canDragonTravel)
    }
}
