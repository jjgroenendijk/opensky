// `PathToReference` waits: each ends when its actor's walk ends, true on arrival.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import Testing

struct ScriptPathWaitsTests {
    private func readout(
        _ actor: ReferenceKey, _ state: NPCMovementState, starts: Int = 1, stops: Int = 0
    ) -> NPCMovementReadout {
        var readout = NPCMovementReadout(
            actor: actor, state: state, feetPosition: .zero, yaw: 0,
            waypointIndex: 0, waypointCount: 1, gait: .walk, repathCount: 0
        )
        var commands = NPCMoveCommandCounts()
        commands.starts = starts
        commands.stops = stops
        readout.commands = commands
        return readout
    }

    @Test func aWaitEndsWhenTheWalkEnds() {
        var waits = ScriptPathWaits()
        let walker = ReferenceKey.generated(1)
        let quitter = ReferenceKey.generated(2)
        waits.wait(10, for: walker, readout: readout(walker, .moving))
        waits.wait(11, for: quitter, readout: readout(quitter, .moving))
        #expect(waits.settle([readout(walker, .moving), readout(quitter, .gaveUp)]) == [11: false])
        #expect(waits.count == 1)
        #expect(waits.settle([readout(walker, .awaitingRepath)]).isEmpty)
        #expect(waits.settle([readout(walker, .arrived)]) == [10: true])
        #expect(waits.isEmpty)
    }

    /// The next walk of the actor arrives, which says nothing about the walk of the call.
    @Test func aStoppedOrReplacedWalkNeverAnswers() {
        var waits = ScriptPathWaits()
        let replaced = ReferenceKey.generated(1)
        let stopped = ReferenceKey.generated(2)
        waits.wait(10, for: replaced, readout: readout(replaced, .moving))
        waits.wait(11, for: stopped, readout: readout(stopped, .moving))
        #expect(waits.settle([
            readout(replaced, .arrived, starts: 2), readout(stopped, .halted, stops: 1)
        ]).isEmpty)
        #expect(waits.isEmpty)
    }

    /// With a percent of 0 the actor never moves. It arrives only when it is already there.
    @Test(arguments: [(Float(0), true), (300, false)])
    @MainActor
    func aWalkOfNoSpeedEndsOnlyAtTheTarget(distance: Float, arrives: Bool) {
        let walker = ReferenceKey.generated(1)
        let goal = SIMD3<Float>(distance, 0, 0)
        var start = NPCMovementRuntimeTests.start(
            actor: walker, path: NPCMovementRuntimeTests.path(waypoints: [goal], target: goal)
        )
        start.gait = .walk
        start.walkRunBlend = ScriptPathWaits.walkRunBlend(ofWalkShare: 0)
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)
        var waits = ScriptPathWaits()
        waits.wait(10, for: walker, readout: runtime.readouts().first)
        for _ in 0 ..< 600 {
            runtime.advance(by: 0.05, world: NPCMovementRuntimeTests.world())
        }
        let answers = waits.settle(runtime.readouts())
        #expect(answers == (arrives ? [10: true] : [:]))
        #expect(runtime.readouts().first?.feetPosition == .zero)
    }

    @Test func theSpeedIsAShareOfTheWalk() {
        #expect(ScriptPathWaits.walkRunBlend(ofWalkShare: 1) == 0)
        #expect(ScriptPathWaits.walkRunBlend(ofWalkShare: 0.5) == -0.5)
        #expect(ScriptPathWaits.walkRunBlend(ofWalkShare: 0) == -1)
    }
}
