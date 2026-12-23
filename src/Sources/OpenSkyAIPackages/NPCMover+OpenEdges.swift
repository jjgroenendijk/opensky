// Which open navmesh edges a steered walker keeps in mind, and when it is about to walk over
// one. See docs/skyrim/ai/velocity-obstacles.md#open-navmesh-edges.

import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

/// The moved chains of open edges near a walker, collected where it stood then.
nonisolated struct NPCOpenEdges: Equatable, Sendable {
    /// Below this deceleration a walker has no stopping distance.
    static let leastDeceleration: Float = 5

    private(set) var chains: [[SIMD2<Float>]] = []
    private var place: SIMD3<Float>?
    private var seconds: Float = 0

    init(chains: [[SIMD2<Float>]] = []) {
        self.chains = chains
    }

    /// Collects the chains again after half the stopping distance, or after the time the
    /// walker needs for the whole of it.
    @MainActor
    mutating func update(_ mover: NPCMover, frameTime: Float, world: NPCMovementWorld) {
        let speed = mover.speed(of: .walk)
        let deceleration = mover.deceleration
        guard deceleration > Self.leastDeceleration, speed > 0 else {
            self = NPCOpenEdges()
            return
        }
        let reach = speed * speed / (2 * deceleration)
        let feet = mover.controller.feetPosition
        seconds += max(frameTime, 0)
        if let place, simd_distance(place, feet) <= reach / 2, seconds <= reach / speed {
            return
        }
        chains = world.openEdgeChains(feet, reach, mover.avoidanceHalfSize.x)
        place = feet
        seconds = 0
    }
}

extension NPCMover {
    /// How far ahead the walker looks for an edge its path does not cross.
    static let leaveSeconds: Float = 1 / 30

    /// The walker is about to cross an open edge outward that the path ahead does not cross.
    func leavesNavmesh(frameTime: Float) -> Bool {
        guard usesVelocityObstacles, frameTime > 0, let moved = lastStep?.moved else {
            return false
        }
        let feet = SIMD2(controller.feetPosition.x, controller.feetPosition.y)
        let velocity = SIMD2(moved.x, moved.y) / frameTime
        let ahead = [feet] + path.waypoints.dropFirst(waypointIndex).map { SIMD2($0.x, $0.y) }
        return openEdges.chains.contains { chain in
            Self.crosses(chain, from: feet, by: velocity * Self.leaveSeconds)
                && !zip(ahead, ahead.dropFirst()).contains { leg in
                    Self.crosses(chain, from: leg.0, by: leg.1 - leg.0)
                }
        }
    }

    private static func crosses(
        _ chain: [SIMD2<Float>], from point: SIMD2<Float>, by move: SIMD2<Float>
    ) -> Bool {
        zip(chain, chain.dropFirst()).contains { piece in
            VelocityObstacleEdges.crossing(of: piece, from: point, along: move)
                .map { $0 <= 1 } ?? false
        }
    }
}
