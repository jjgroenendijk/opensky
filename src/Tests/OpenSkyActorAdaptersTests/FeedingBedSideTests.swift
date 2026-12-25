// Which entry point of a bed the player feeds from. See condition-functions-states.md#feeding.

@testable import OpenSkyActorAdapters
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import Testing

struct FeedingBedSideTests {
    /// Open on the right (4) and the left (8).
    private static func seat(at x: Float, isEnabled: Bool = true) -> FurnitureSeat {
        FurnitureSeat(
            position: SIMD3(x, 0, 0), heading: 0, animationType: FurnitureSeat.sleepAnimation,
            keyword: nil, entryPoints: 4 | 8, isEnabled: isEnabled
        )
    }

    private static func sleeper(entry: UInt16, isInstant: Bool) -> FurnitureOccupancy {
        FurnitureOccupancy(
            seat: PackageSeat(furniture: .generated(9), index: 0, seat: seat(at: 0)),
            entry: entry, isInstant: isInstant
        )
    }

    @Test func theSleepersOwnSideComesFirst() {
        let side = FeedingBedSide.pick(
            sleeper: Self.sleeper(entry: 8, isInstant: false), seats: [Self.seat(at: 0)],
            player: SIMD3(100, 0, 0)
        )
        #expect(side?.entry == 8)
        #expect(side?.isLeft(by: SIMD3(-48, 40, 0)) == false)
        #expect(side?.isLeft(by: SIMD3(-48, 41, 0)) == true)
    }

    /// A sleeper that a cell load put into the bed has no side of its own.
    @Test func otherwiseTheSideNearestToThePlayerCounts() {
        let sleeper = Self.sleeper(entry: 8, isInstant: true)
        let near = FeedingBedSide.pick(
            sleeper: sleeper, seats: [Self.seat(at: 0), Self.seat(at: 200)],
            player: SIMD3(300, 0, 0)
        )
        #expect(near?.seat.position.x == 200)
        #expect(near?.entry == 4)
        #expect(FeedingBedSide.pick(
            sleeper: sleeper, seats: [Self.seat(at: 0, isEnabled: false)], player: .zero
        ) == nil)
    }
}
