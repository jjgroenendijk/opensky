// Every ride goes into a save and comes back at a load.

import OpenSkyFormatsESM
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct RideSessionTests {
    private static let rider = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let horse = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private let host = SessionHost()

    @Test func aSaveKeepsTheRidesOfThePlayerAndOthers() {
        host.fakePackages.savedRidesResult = [Self.rider: Self.horse]
        host.fakeMountWorld.savedRideResult = SavedRide(carrier: nil, lastMount: Self.horse)
        RuntimeStateRideSave.store(from: host)
        let rides = host.fakeWorldState.setCalls.map { $0.component as? SavedRide }
        #expect(rides.count == 2)
        #expect(rides.contains(SavedRide(carrier: Self.horse)))
        #expect(rides.contains(SavedRide(carrier: nil, lastMount: Self.horse)))
    }

    @Test func aLoadGivesAnNPCItsMountAndEmptiesTheStore() {
        host.fakeWorldState.sortedDirtyKeysResult = [Self.rider]
        host.fakeWorldState.componentResult = SavedRide(carrier: Self.horse)
        RuntimeStateRideSave.restore(into: host)
        #expect(host.fakePackages.resumeRidesCalls == [[Self.rider: Self.horse]])
        #expect(host.fakeMountWorld.resumeRideCalls == [nil])
        #expect(host.fakeWorldState.resetKindForCalls.map(\.kind) == [.savedRide])
        #expect(host.fakeVehicleWorld.setVehicleCalls.isEmpty)
    }

    @Test func theRideOfThePlayerGoesToTheMounts() {
        let ride = SavedRide(carrier: Self.horse, lastMount: Self.horse)
        host.fakeWorldState.sortedDirtyKeysResult = [.player]
        host.fakeWorldState.componentResult = ride
        RuntimeStateRideSave.restore(into: host)
        #expect(host.fakeMountWorld.resumeRideCalls == [ride])
        #expect(host.fakePackages.resumeRidesCalls == [[:]])
    }

    /// Without a world no vehicle exists any more.
    @Test func aVehicleThatIsGoneIsLeftOut() {
        host.fakeWorldState.sortedDirtyKeysResult = [Self.rider]
        host.fakeWorldState.componentResult = SavedRide(carrier: Self.horse, seat: .vehicle)
        RuntimeStateRideSave.restore(into: host)
        #expect(host.fakeVehicleWorld.setVehicleCalls.isEmpty)
        #expect(host.fakePackages.resumeRidesCalls == [[:]])
    }
}
