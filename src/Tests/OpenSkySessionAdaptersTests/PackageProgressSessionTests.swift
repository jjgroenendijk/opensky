// The places of the actors in their packages go into a save and come back at a load.

import Foundation
import OpenSkyFormatsESM
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct PackageProgressSessionTests {
    private static let walker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let dragon = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let run = SavedPackageRun(
        package: FormID(0x130), steps: [SavedPackageStep(node: 0, stop: 2)]
    )
    private let host = SessionHost()

    @Test func aSaveKeepsTheRunAndTheFlightOfEachActor() {
        host.fakePackages.savedRunsResult = [Self.walker: Self.run, Self.dragon: Self.run]
        host.fakeDragonFlight.savedFlightsResult = [Self.dragon: true]
        RuntimeStatePackageProgressSave.store(from: host)
        let states = host.fakeWorldState.setCalls.map { $0.component as? PackageProgressState }
        #expect(states == [
            PackageProgressState(run: Self.run), PackageProgressState(run: Self.run, flies: true)
        ])
        #expect(host.fakeWorldState.resetKindForCalls.isEmpty)
    }

    @Test func aLoadGivesThemBackAndEmptiesTheStore() {
        host.fakeWorldState.sortedDirtyKeysResult = [Self.dragon]
        host.fakeWorldState.componentResult = PackageProgressState(run: Self.run, flies: true)
        RuntimeStatePackageProgressSave.restore(into: host)
        #expect(host.fakePackages.resumeRunsCalls == [[Self.dragon: Self.run]])
        #expect(host.fakeDragonFlight.resumeFlightsCalls == [[Self.dragon: true]])
        #expect(host.fakeWorldState.resetKindForCalls.map(\.kind) == [.packageProgress])
    }

    /// An older save holds no place, so every actor starts its package again.
    @Test func aSaveWithoutPlacesGivesNone() {
        host.fakeWorldState.sortedDirtyKeysResult = [Self.dragon]
        RuntimeStatePackageProgressSave.restore(into: host)
        #expect(host.fakePackages.resumeRunsCalls == [[:]])
        #expect(host.fakeDragonFlight.resumeFlightsCalls == [[:]])
    }
}
