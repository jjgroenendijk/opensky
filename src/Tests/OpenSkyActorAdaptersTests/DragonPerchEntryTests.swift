// How the dragon flight adapter seats a dragon on a perch and takes it off again.

@testable import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct DragonPerchEntryTests {
    private let host = ActorHost()

    /// The perch entry asks the idle runtime for the instant entry on the perch, and the
    /// take-off ends that seat without an exit clip.
    @Test func thePerchEntryAndTakeOffGoThroughTheIdleRuntime() {
        let idles = FakeIdlePort.standing()
        idles.enterFurnitureInstantlyResult = true
        host.fakeIdleWorld.idles = idles
        let flight = DragonFlightWorldAdapter(game: host, stage: nil)
        let dragon = ReferenceKey.generated(7)
        let perch = DragonPerch(reference: .generated(40), feet: .zero, yaw: 0)
        #expect(flight.enterPerchInstantly(dragon, on: perch))
        #expect(idles.enterFurnitureInstantlyCalls.map(\.use.furniture) == [.generated(40)])
        #expect(idles.enterFurnitureInstantlyCalls.first?.use.sitState == .loading)
        flight.leavePerch(dragon)
        #expect(idles.leaveFurnitureCalls.map(\.exit) == [.instant])
        flight.recordPerch(dragon, on: perch)
        flight.recordPerch(dragon, on: nil)
        #expect(idles.recordFurnitureCalls.map(\.use?.furniture) == [.generated(40), nil])
        #expect(idles.recordFurnitureCalls.first?.use?.sitState == .notSitting)
    }
}
