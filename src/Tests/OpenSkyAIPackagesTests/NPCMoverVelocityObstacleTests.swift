// Walkers of a race with flags 2 `0x1`: they steer round each other, wait when no heading
// is clear, and are failed after waiting a second. Rules: docs/skyrim/ai/velocity-obstacles.md.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCMoverVelocityObstacleTests {
    private static let west = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
    private static let east = ReferenceKey.plugin(name: "movement.esm", objectID: 2)

    private static func start(
        _ key: ReferenceKey, from: Float, to target: SIMD3<Float>,
        in runtime: inout NPCMovementRuntime
    ) {
        let path = NPCMovementRuntimeTests.path(waypoints: [target], target: target)
        let started = runtime.start(NPCMoveStart(
            actor: key, formID: FormID(key == west ? 1 : 2),
            placement: PlacedReference.Placement(position: SIMD3(from, 0, 0), rotation: .zero),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path
        ))
        #expect(started)
    }

    /// Two walkers head-on: the lower-ranked one turns aside, and both arrive.
    @Test func walkersHeadOnSteerAsideAndArrive() {
        var runtime = NPCMovementRuntime()
        Self.start(Self.west, from: 0, to: SIMD3(600, 0, 0), in: &runtime)
        Self.start(Self.east, from: 600, to: SIMD3(0, 0, 0), in: &runtime)
        var world = NPCMovementRuntimeTests
            .world(repath: { NPCMovementRuntimeTests.straightPath($0) })
        world.usesVelocityObstacles = { _ in true }
        var steered = false
        for _ in 0 ..< 900 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 1 / 60, world: world)
            let readouts = runtime.readouts()
            #expect(readouts.filter { $0.state == .moving }
                .allSatisfy { $0.steering?.usesVelocityObstacles == true })
            if readouts.contains(where: { $0.steering?.heading != nil }) {
                steered = true
                #expect(readouts.compactMap(\.steering).first { $0.heading != nil }?.text
                    .hasPrefix("velocityObstacles heading") == true)
            }
        }
        #expect(steered)
        #expect(runtime.activeMoverCount == 0)
    }

    /// An actor standing on the goal holds the walker; after a second it is failed. Without
    /// velocity obstacles, or with an undetected player there, it goes on.
    @Test(arguments: [
        (true, ReferenceKey.plugin(name: "movement.esm", objectID: 9), false),
        (false, ReferenceKey.plugin(name: "movement.esm", objectID: 9), true),
        (true, ReferenceKey.player, true)
    ])
    func anActorOnTheGoalHoldsTheWalker(obstacles: Bool, standing: ReferenceKey, arrives: Bool) {
        var runtime = NPCMovementRuntime()
        Self.start(Self.west, from: 0, to: SIMD3(400, 0, 0), in: &runtime)
        var world = NPCMovementRuntimeTests
            .world(repath: { NPCMovementRuntimeTests.straightPath($0) })
        world.usesVelocityObstacles = { _ in obstacles }
        world.detectsPlayer = { _ in false }
        world
            .standingActors = { [NPCNeighbour(key: standing, position: SIMD2(400, 0), radius: 20)] }
        var waited: Float = 0
        var states: [NPCMovementState] = []
        for _ in 0 ..< 600 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 1 / 30, world: world)
            if let readout = runtime.readouts().first {
                waited = max(waited, readout.steering?.blockedSeconds ?? 0)
                states.append(readout.state)
            }
        }
        if arrives {
            #expect(waited == 0)
            #expect(!states.contains(.gaveUp))
        } else {
            #expect(waited > NPCActorAvoidance.blockedLimit)
            #expect(runtime.readouts().first.map { $0.state == .gaveUp } ?? true)
        }
    }

    /// A walker that would meet a standing actor within a second of walking straight on
    /// skips its turn in place; with nobody ahead it stands and turns first.
    @Test(arguments: [true, false])
    func anActorAheadSkipsTheStartTurn(actorAhead: Bool) {
        var runtime = NPCMovementRuntime()
        Self.start(Self.west, from: 0, to: SIMD3(-400, 0, 0), in: &runtime)
        var world = NPCMovementRuntimeTests
            .world(repath: { NPCMovementRuntimeTests.straightPath($0) })
        world.usesVelocityObstacles = { _ in true }
        let standing = NPCNeighbour(key: Self.east, position: SIMD2(-60, 0), radius: 20)
        world.standingActors = { actorAhead ? [standing] : [] }
        // The first frame plans a path round the actor, which starts the turn check anew.
        runtime.advance(by: 1 / 60, world: world)
        runtime.advance(by: 1 / 60, world: world)
        #expect(runtime.movers[Self.west]?.startTurn == (actorAhead ? .done : .turning))
    }

    /// The size of a body for the steering is its box, not its collision shape, and at least 16.
    @Test func theObstacleRadiusComesFromTheBox() {
        var neighbour = NPCNeighbour(key: Self.east, position: .zero, radius: 40)
        neighbour.halfSize = SIMD2(12, 25)
        #expect(NPCActorAvoidance.avoidRadius(of: neighbour) == 25)
        neighbour.isAIMoving = true
        neighbour.velocity = SIMD2(100, 0)
        #expect(NPCMover.rank(of: neighbour) == .moving(size: 25, order: 2))
        neighbour.isDown = true
        #expect(NPCMover.rank(of: neighbour) == .down)
    }

    /// A walker whose next step leaves the navmesh asks for a new path, unless the path
    /// ahead crosses the same edge.
    @Test(arguments: [false, true])
    func aWalkerAboutToLeaveTheNavmeshAsksAgain(pathCrosses: Bool) {
        let target = pathCrosses ? SIMD3<Float>(0, 400, 0) : SIMD3(400, 0, 0)
        var mover = NPCMover(start: NPCMovementRuntimeTests.start(
            actor: Self.west, path: NPCMovementRuntimeTests.path(
                waypoints: [target], target: target
            )
        ))
        mover.usesVelocityObstacles = true
        mover.openEdges = NPCOpenEdges(chains: [[SIMD2(100, 1), SIMD2(-100, 1)]])
        var step = NPCMoveStepReadout(speed: 100)
        step.moved = SIMD3(0, 2, 0)
        mover.lastStep = step
        #expect(mover.leavesNavmesh(frameTime: 1 / 60) == !pathCrosses)
        mover.usesVelocityObstacles = false
        #expect(!mover.leavesNavmesh(frameTime: 1 / 60))
    }
}
