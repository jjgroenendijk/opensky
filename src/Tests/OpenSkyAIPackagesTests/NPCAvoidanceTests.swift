// Walkers and actor bodies: zones round standing actors, solid bodies, a towing horse that
// waits, and a taken marker that counts as reached.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCAvoidanceTests {
    private static let other = ReferenceKey.plugin(name: "movement.esm", objectID: 9)

    private static func neighbour(_ x: Float, _ y: Float) -> NPCNeighbour {
        NPCNeighbour(key: other, position: SIMD2(x, y), radius: 20)
    }

    /// A standing actor ahead on the path gets a zone; one behind, one moving, and one out
    /// of watch range do not.
    @Test func onlyStandingActorsAheadGetAZone() {
        let path: [SIMD2<Float>] = [SIMD2(200, 0), SIMD2(200, 200)]
        let actors = [
            Self.neighbour(150, 0), Self.neighbour(-50, 0), Self.neighbour(200, 100),
            NPCNeighbour(key: Self.other, position: SIMD2(100, 0), radius: 20, speed: 80),
            Self.neighbour(200, 900)
        ]
        let walker = NPCNeighbour(key: Self.other, position: .zero, radius: 20)
        let ahead = NPCActorAvoidance.ahead(on: path, from: walker, neighbours: actors)
        #expect(ahead.map(\.position) == [SIMD2(150, 0), SIMD2(200, 100)])
        let zones = NPCActorAvoidance.zones(round: ahead, feetHeight: 5)
        #expect(zones.first == NavigationAvoidZone(center: SIMD3(150, 0, 5), radius: 31, cost: 24))
    }

    @Test func aStuckWalkerAvoidsTheSpotOneRadiusAhead() {
        let zone = NPCActorAvoidance.stuckZone(
            feet: SIMD3(0, 0, 10), toward: SIMD3(0, 300, 40), radius: 20
        )
        #expect(simd_distance(zone?.start ?? .zero, SIMD3(0, 20, 10)) < 0.001)
        #expect(zone?.radius == 20)
        #expect(zone?.cost == 32)
        #expect(NPCActorAvoidance.stuckZone(feet: .zero, toward: .zero, radius: 20) == nil)
    }

    @Test func aMarkerTakenByANeighbourCountsAsReached() {
        let marker = SIMD2<Float>(100, 0)
        #expect(NPCAvoidance.isTaken(
            marker, from: SIMD2(52, 0), within: (20, 12),
            neighbours: [Self.neighbour(100, 0)]
        ))
        #expect(!NPCAvoidance.isTaken(
            marker, from: SIMD2(0, 0), within: (20, 12),
            neighbours: [Self.neighbour(100, 0)]
        ))
    }

    /// Two actors walking at each other along one line never overlap by more than one
    /// frame's step each: each body is solid, and each sees where the other stood last frame.
    @Test func twoWalkersHeadOnDoNotOverlap() {
        let west = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
        let east = ReferenceKey.plugin(name: "movement.esm", objectID: 2)
        var runtime = NPCMovementRuntime()
        for (key, from, to) in [(west, Float(0), Float(400)), (east, Float(400), Float(0))] {
            let path = NPCMovementRuntimeTests.path(
                waypoints: [SIMD3(to, 0, 0)], target: SIMD3(to, 0, 0)
            )
            let started = runtime.start(NPCMoveStart(
                actor: key, formID: FormID(key == west ? 1 : 2),
                placement: PlacedReference.Placement(position: SIMD3(from, 0, 0), rotation: .zero),
                scale: 1, capsule: .standard, configuration: .synthetic, path: path
            ))
            #expect(started)
        }
        var closest = Float.greatestFiniteMagnitude
        for _ in 0 ..< 600 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 1 / 60, world: NPCMovementRuntimeTests.world())
            let feet = runtime.readouts().map(\.feetPosition)
            if feet.count == 2 {
                let gap = simd_distance(SIMD2(feet[0].x, feet[0].y), SIMD2(feet[1].x, feet[1].y))
                closest = min(closest, gap)
            }
        }
        #expect(closest >= PlayerCapsule.standard.radius * 2 - 4)
    }

    /// A horse that tows a cart does not go round an actor standing on its line: the body
    /// stops it until the actor moves. Without a cart it plans a path round the actor.
    @Test(arguments: [true, false])
    func aHorseThatTowsACartStopsBehindAStandingActor(tows: Bool) {
        let horse = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
        var runtime = NPCMovementRuntime()
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(400, 0, 0)], target: SIMD3(400, 0, 0)
        )
        let started = runtime.start(NPCMoveStart(
            actor: horse, formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path
        ))
        #expect(started)
        let asked = ZoneLog()
        var world = NPCMovementRuntimeTests.world(repath: { query in
            asked.zones = query.avoidZones
            return .path(NPCMovementRuntimeTests.path(
                waypoints: [SIMD3(200, 120, 0), SIMD3(400, 0, 0)], target: SIMD3(400, 0, 0)
            ))
        })
        world.standingActors = { [Self.neighbour(200, 0)] }
        if tows {
            world.vehicleActors = [horse: [77]]
        }
        for _ in 0 ..< 200 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.05, world: world)
        }
        let readout = runtime.readouts().first
        if tows {
            #expect(readout?.state != .arrived)
            #expect((readout?.feetPosition.x ?? 400) < 200 - 20)
            #expect(asked.zones.isEmpty)
        } else {
            #expect(readout == nil || readout?.state == .arrived)
            #expect(asked.zones.map(\.radius) == [31])
        }
    }

    /// A body a little off the line still holds a towing horse: it does not slide round it
    /// and overtake, but a body beside the line lets it pass.
    @Test func aTowingHorseWaitsBehindABodyThatIsSlightlyOffItsLine() {
        let near = NPCAvoidance.blocksTow(
            direction: SIMD2(1, 0), from: .zero, radius: 40, neighbours: [Self.neighbour(150, 30)]
        )
        let beside = NPCAvoidance.blocksTow(
            direction: SIMD2(1, 0), from: .zero, radius: 40, neighbours: [Self.neighbour(150, 90)]
        )
        let behind = NPCAvoidance.blocksTow(
            direction: SIMD2(1, 0), from: .zero, radius: 40, neighbours: [Self.neighbour(-100, 0)]
        )
        #expect(near)
        #expect(!beside)
        #expect(!behind)
    }
}

/// The avoid zones of the last path request.
private final class ZoneLog {
    var zones: [NavigationAvoidZone] = []
}
