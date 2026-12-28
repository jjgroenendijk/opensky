// A walker that is knocked down keeps its path, and the distance it was thrown decides what
// becomes of it (docs/skyrim/physics/ragdoll.md#the-walk-and-the-package).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCFallenWalkTests {
    private static let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
    private static let goal = SIMD3<Float>(4000, 0, 0)

    private final class Searches {
        var count = 0
    }

    private let searches = Searches()

    private var world: NPCMovementWorld {
        NPCMovementRuntimeTests.world(repath: { [searches] query in
            searches.count += 1
            return NPCMovementRuntimeTests.straightPath(query)
        })
    }

    /// A walker after two seconds of walking, which falls and lies `sideways` of its path.
    private func fallen(sideways: Float) -> NPCMovementRuntime {
        var runtime = NPCMovementRuntime()
        var start = NPCMovementRuntimeTests.start(
            actor: Self.actor,
            path: NPCMovementRuntimeTests.path(waypoints: [Self.goal], target: Self.goal)
        )
        start.gait = .walk
        let started = runtime.start(start)
        #expect(started)
        for _ in 0 ..< 120 {
            runtime.advance(by: 1.0 / 60, world: world)
        }
        let face = NPCMovementRuntimeTests.face(actor: Self.actor, target: .zero)
        let feet = runtime.takeFallen(face).feetPosition
        #expect(feet.x > 300)
        runtime.steerRidden(
            Self.actor, to: feet + SIMD3(0, sideways, 0), yaw: .pi / 2, cell: nil
        )
        return runtime
    }

    @Test func nothingHearsOfAWalkThatOnlyWaits() {
        var runtime = fallen(sideways: 10)
        var reasons: [NPCMovementSettleReason] = []
        runtime.onPersist = { reasons.append($0.reason) }
        runtime.advance(by: 1, world: world)
        #expect(runtime.activeMoverCount == 0)
        runtime.raiseFallen(Self.actor)
        #expect(runtime.activeMoverCount == 0, "something still holds the actor")
        runtime.releaseRidden(Self.actor)
        runtime.raiseFallen(Self.actor)
        #expect(runtime.activeMoverCount == 1)
        #expect(reasons == [.save])
    }

    /// Near its path, off it, and so far that the stuck check fires.
    @Test(arguments: [(Float(60), 0, false), (200, 1, false), (500, 0, true)])
    func theThrowDecidesWhatBecomesOfTheWalk(sideways: Float, newPaths: Int, fails: Bool) {
        var runtime = fallen(sideways: sideways)
        runtime.releaseRidden(Self.actor)
        runtime.raiseFallen(Self.actor)
        for _ in 0 ..< 30 {
            runtime.advance(by: 1.0 / 60, world: world)
        }
        #expect(searches.count == newPaths)
        #expect(runtime.activeMoverCount == (fails ? 0 : 1))
        let outcome = runtime.takePathOutcomes().first?.outcome
        if case let .failed(failure) = outcome {
            #expect(fails)
            #expect(failure.cause == .stuck)
        } else {
            #expect(!fails)
        }
    }

    @Test func aStoppedOrReplacedWalkDoesNotComeBack() {
        var runtime = fallen(sideways: 10)
        var reasons: [NPCMovementSettleReason] = []
        runtime.onPersist = { reasons.append($0.reason) }
        let stopped = runtime.stop(Self.actor)
        #expect(stopped)
        #expect(reasons == [.halt])
        runtime.releaseRidden(Self.actor)
        runtime.raiseFallen(Self.actor)
        #expect(runtime.activeMoverCount == 0)
        let again = runtime.stop(Self.actor)
        #expect(!again)
    }

    @Test func aStandingActorFallsWithoutAWalk() {
        var runtime = NPCMovementRuntime()
        _ = runtime.takeFallen(NPCMovementRuntimeTests.face(actor: Self.actor, target: .zero))
        runtime.releaseRidden(Self.actor)
        runtime.raiseFallen(Self.actor)
        #expect(runtime.activeMoverCount == 0)
        #expect(runtime.riddenHold(of: Self.actor) == nil)
    }
}
