// The player's ride of a loaded save waits for the mount, and a save names what the player rides.

import Foundation
@testable import OpenSkyActorAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct SavedRideTests {
    private static let horse = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private let host = ActorHost()
    private let vehicles = FakeVehiclePort()
    private let core = FakeVehicleCorePort()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let mounts: MountWorldAdapter

    init() throws {
        vehicles.core = core
        host.fakeVehicleWorld.vehicles = vehicles
        host.fakeScripts.bridge = bridge
        bridge.placementResult = try ReferencePlacement(
            state: ReferenceState(baseline: Self.entry()), location: .interior(FormID(0x900))
        )
        mounts = MountWorldAdapter(game: host, stage: nil)
    }

    private static func entry() throws -> RuntimeReferenceEntry {
        var base = Data()
        base.appendUInt32(0x700)
        let reference = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x21,
            data: ESMFixture.field("NAME", base) + ESMFixture.field("DATA", Data(count: 24))
        )))
        return RuntimeReferenceEntry(
            key: horse, formID: FormID(0x21), isPersistent: true, record: .reference(reference)
        )
    }

    @Test func aPlayerWhoNeverRodeHasNoRide() {
        #expect(mounts.savedRide() == nil)
        vehicles.playersLastMount = Self.horse
        #expect(mounts.savedRide() == SavedRide(carrier: nil, lastMount: Self.horse))
    }

    @Test func aScriptsVehicleIsSavedAsOne() {
        core.boardedRiders = [.player]
        core.links = [
            .player: VehicleLink(carrier: Self.horse, seat: .fixed(matrix_identity_float4x4))
        ]
        #expect(mounts.savedRide() == SavedRide(carrier: Self.horse, seat: .vehicle))
        mounts.resumeRide(mounts.savedRide())
        #expect(mounts.waitingRide == nil, "the vehicles take that link")
    }

    @Test func theRideWaitsUntilTheMountIsThere() {
        let ride = SavedRide(carrier: Self.horse, lastMount: Self.horse)
        vehicles.playersLastMount = Self.horse
        mounts.resumeRide(ride)
        #expect(vehicles.resumeLastMountCalls == [Self.horse])
        mounts.advanceSavedRide()
        #expect(host.fakeMounts.resumeCalls.isEmpty, "the horse is not loaded")
        #expect(mounts.savedRide() == ride, "the next save keeps it")

        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.horse, feet: .one)
        host.fakeVehicleWorld.vehicleHasBoneResult = true
        mounts.advanceSavedRide()
        #expect(host.fakeMounts.resumeCalls.count == 1)
        #expect(mounts.waitingRide == ride, "the player's graph cannot take it yet")
        host.fakeMounts.resumeResult = []
        mounts.advanceSavedRide()
        #expect(mounts.waitingRide == nil)
    }

    @Test func aMountThatIsGoneEndsTheWait() {
        bridge.placementResult = nil
        mounts.resumeRide(SavedRide(carrier: Self.horse))
        mounts.advanceSavedRide()
        #expect(mounts.waitingRide == nil)
        #expect(host.fakeMounts.resumeCalls.isEmpty)
    }

    @Test func aNewSessionEndsTheWait() {
        mounts.resumeRide(SavedRide(carrier: Self.horse))
        mounts.endRides()
        #expect(mounts.waitingRide == nil)
    }
}
