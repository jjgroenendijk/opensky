// A walker whose new path has no waypoint left to walk has arrived; it does not keep
// walking past the end of the path.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
@testable import OpenSkyNavigation
@testable import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCMoverRepathTests {
    @Test func aRepathThatEndsAtTheFeetArrives() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(400, 0, 0)], target: SIMD3(400, 0, 0)
        )
        var mover = NPCMover(start: NPCMoveStart(
            actor: .plugin(name: "movement.esm", objectID: 1), formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path, gait: nil
        ))
        let world = NPCMovementRuntimeTests.world(repath: { query in
            .path(NPCMovementRuntimeTests.path(waypoints: [query.start], target: query.start))
        })
        var emissions = NPCMoverEmissions()

        #expect(mover.replacePath(avoiding: [], world: world, emissions: &emissions))
        #expect(mover.state == .arrived)
        #expect(mover.readout.waypointIndex == mover.readout.waypointCount)
    }
}
