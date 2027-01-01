// Where a dragon starts the approach of a grab, and the land tests of its way
// (docs/skyrim/world/dragon-grab.md#the-approach).

@testable import OpenSkyActorPresentation
@testable import OpenSkyWorldInterface
import simd
import Testing

struct DragonGrabRulesTests {
    private static let aim = SIMD3<Float>(20000, 0, 0)
    private static let dragon = SIMD3<Float>(0, 0, 3000)

    private static func plan(
        from dragon: SIMD3<Float> = dragon, skips: Bool = false,
        clips: [DragonSequenceClip] = DragonGrabTests.clips,
        ground: @escaping (SIMD2<Float>) -> Float? = { _ in nil }
    ) -> DragonGrabPlan? {
        DragonGrabClips(clips).flatMap {
            DragonGrabRules.plan(
                from: dragon, to: aim, clips: $0,
                clearance: DragonLandingClearance(radius: 400, maxHeight: ground),
                skipsLandTests: skips
            )
        }
    }

    @Test func theStraightLineComesFirst() throws {
        let plan = try #require(Self.plan())
        #expect(simd_distance(plan.start, SIMD3(18466, 0, 1533)) < 1)
        #expect(plan.clipSpeed == 1534)
        #expect(plan.aim == Self.aim)
    }

    @Test func aSequenceHasThreeLoadedClips() {
        #expect(DragonGrabClips(Array(DragonGrabTests.clips.prefix(2))) == nil)
        var loading = DragonGrabTests.clips
        loading[1] = DragonGrabTests.clip("Action", .zero, id: 2)
        #expect(Self.plan(clips: loading) == nil)
    }

    /// A start point within two radii of the dragon is no use, so the next nearest wins.
    @Test func aStartTooNearTheDragonIsPassedOver() throws {
        let plan = try #require(Self.plan(from: SIMD3(18000, 0, 3000)))
        #expect(abs(plan.start.y) > 1000)
    }

    @Test func groundAtTheTargetStopsTheGrab() {
        #expect(Self.plan { _ in 34 } != nil)
        let tower: (SIMD2<Float>) -> Float? = {
            simd_distance($0, SIMD2(20000, 0)) < 200 ? 35 : nil
        }
        #expect(Self.plan(ground: tower) == nil)
        #expect(Self.plan(skips: true, ground: tower) != nil)
    }

    /// A hill on the straight way in leaves the other directions.
    @Test func aHillInTheWayTurnsTheApproach() throws {
        let hill: (SIMD2<Float>) -> Float? = {
            simd_distance($0, SIMD2(18466, 0)) < 300 ? 5000 : nil
        }
        let plan = try #require(Self.plan(ground: hill))
        #expect(abs(plan.start.y) > 1000)
        #expect(try #require(Self.plan(skips: true, ground: hill)).start.y.magnitude < 1)
    }

    @Test func theHeadingIsTheDragonsOwnAtThePlace() {
        let state = DragonFlightState(feet: .zero, yaw: 1, phase: .acting)
        #expect(DragonGrabPlace(point: SIMD3(0.05, 0, 500), from: state).yaw == 1)
        let ahead = DragonGrabPlace(point: SIMD3(0, 10, 0), from: state)
        #expect(abs(ahead.yaw - .pi / 2) < 0.001)
    }

    @Test func theEntryDirectionIsAShareOfATurn() {
        #expect(abs(DragonFlightRules.entryDirection(from: .pi / 2, to: 0) - 0.25) < 0.001)
        #expect(abs(DragonFlightRules.entryDirection(from: 0, to: .pi / 2) - 0.75) < 0.001)
    }
}
