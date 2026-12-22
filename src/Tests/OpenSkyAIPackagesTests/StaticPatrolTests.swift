// A static-pathing patrol walks one path through all its markers and is done only at the
// last one (docs/skyrim/ai/static-pathing-patrols.md).

@testable import OpenSkyAIPackages
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct StaticPatrolTests {
    private static func patrol(repeats: Bool = false) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(
            kind: .patrol, center: .zero, destination: SIMD3(100, 0, 0)
        )
        setup.path = [SIMD3(200, 0, 0), SIMD3(300, 0, 0)]
        setup.repeats = repeats
        setup.staticPathing = true
        return PackageProcedureMachine(setup: setup)
    }

    private static let walk: [PackageProcedureCommand] = [
        .moveAlong([SIMD3(100, 0, 0), SIMD3(200, 0, 0), SIMD3(300, 0, 0)])
    ]

    @Test func itWalksAllMarkersInOneMoveAndEndsAtTheLast() {
        var machine = Self.patrol()
        #expect(machine.start() == Self.walk)
        #expect(!machine.hasReachedArea(SIMD3(100, 0, 0)))
        #expect(machine.handle(.arrived).isEmpty)
        #expect(machine.state == .complete)
    }

    @Test func aRepeatablePatrolWalksTheWholePathAgain() {
        var machine = Self.patrol(repeats: true)
        _ = machine.start()
        #expect(machine.handle(.arrived) == Self.walk)
        #expect(machine.laps == 1)
    }

    /// The patrol asks for its path once: a walk that cannot start leaves it idle until the
    /// package starts again.
    @Test func aWalkThatFailsLeavesThePatrolIdle() {
        var machine = Self.patrol()
        _ = machine.start()
        #expect(machine.handle(.movementFailed).isEmpty)
        #expect(machine.handle(.tick(60)).isEmpty)
        #expect(machine.state == .waiting)
        #expect(machine.start() == Self.walk)
    }

    /// "Start At Nearest" picks the first marker of a navmesh patrol only.
    @Test func startAtNearestDoesNotChangeAStaticPath() {
        let markers: [SIMD3<Float>] = [[0, 0, 0], [100, 0, 0], [200, 0, 0]]
        let base = PackageLeafSetup(setup: PackageProcedureSetup(kind: .patrol, center: .zero))
        let patrol = { (isStatic: Bool) in
            PackageProcedureInputs.patrolSetup(
                base, walk: markers, flags: [false, true, false, isStatic], start: [110, 0, 0]
            ).setup
        }
        #expect(patrol(true).destination == markers[0])
        #expect(patrol(true).path == [markers[1], markers[2]])
        #expect(patrol(false).destination == markers[1])
    }

    @Test func theMoveAlongCommandIsAMove() {
        #expect(Self.walk[0].isMove)
        #expect(PackageProcedureCommand.move(to: .zero).isMove)
    }
}
