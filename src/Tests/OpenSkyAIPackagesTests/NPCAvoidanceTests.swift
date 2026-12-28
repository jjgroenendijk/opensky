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

    /// Every actor in the watch range gets a zone, also one behind; one out of range does not.
    @Test func everyWatchedActorGetsAZone() {
        let actors = [
            Self.neighbour(150, 0), Self.neighbour(-50, 0), Self.neighbour(200, 100),
            Self.neighbour(200, 900)
        ]
        let watched = NPCActorAvoidance.watched(
            from: .zero, speed: 0, halfLength: 16, neighbours: actors
        )
        #expect(watched.map(\.position) == [SIMD2(-50, 0), SIMD2(150, 0), SIMD2(200, 100)])
        let zones = NPCActorAvoidance.zones(round: watched, feetHeight: 5)
        #expect(zones.first == NavigationAvoidZone(
            center: SIMD3(-50, 0, 5), radius: 31, cost: 24, isHard: true
        ))
    }

    /// The range is 3 s of walking, from 256 to 512, plus both sizes. Only ten count.
    @Test func theWatchRangeGrowsWithTheSpeedAndBothSizes() {
        var big = Self.neighbour(600, 0)
        big.halfSize = SIMD2(30, 70)
        func watched(speed: Float, _ actors: [NPCNeighbour]) -> Int {
            NPCActorAvoidance.watched(
                from: .zero, speed: speed, halfLength: 20, neighbours: actors
            ).count
        }
        #expect(watched(speed: 200, [big]) == 1)
        #expect(watched(speed: 100, [big]) == 0)
        #expect(watched(speed: 200, [Self.neighbour(600, 0)]) == 0)
        #expect(watched(speed: 0, (0 ..< 12).map { Self.neighbour(Float($0), 0) }) == 10)
        #expect(NPCActorAvoidance.avoidRadius(of: big) == 70)
        big.halfSize = SIMD2(5, 6)
        #expect(NPCActorAvoidance.avoidRadius(of: big) == 16)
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
    /// The first one to end its walk leaves this world, which names no standing actors.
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
        for _ in 0 ..< 600 where runtime.activeMoverCount == 2 {
            runtime.advance(
                by: 1 / 60,
                world: NPCMovementRuntimeTests
                    .world(repath: { NPCMovementRuntimeTests.straightPath($0) })
            )
            let feet = runtime.readouts().map(\.feetPosition)
            if feet.count == 2, runtime.activeMoverCount == 2 {
                let gap = simd_distance(SIMD2(feet[0].x, feet[0].y), SIMD2(feet[1].x, feet[1].y))
                closest = min(closest, gap)
            }
        }
        #expect(closest >= PlayerCapsule.standard.radius * 2 - 4)
        #expect(closest < PlayerCapsule.standard.radius * 4, "they never met")
    }

    /// A horse that tows a cart does not wait behind an actor standing on its line: it walks
    /// on, pushes the body along, and still arrives. Without a cart it plans a path round it.
    @Test(arguments: [true, false])
    func onlyAHorseWithoutACartGoesRoundAStandingActor(tows: Bool) {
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
        let body = StandingBody()
        world.standingActors = { [Self.neighbour(body.position.x, body.position.y)] }
        if tows {
            world.vehicleActors = [horse: [77]]
        }
        var widest: Float = 0
        for _ in 0 ..< 400 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.05, world: world)
            for push in runtime.takeCharacterPushes() where tows {
                body.position += push.velocity * 0.05
            }
            widest = max(widest, abs(runtime.readouts().first?.feetPosition.y ?? 0))
        }
        let readout = runtime.readouts().first
        #expect(readout == nil || readout?.state == .arrived)
        if tows {
            #expect(body.position.x > 200)
        } else {
            #expect(widest > 20)
            #expect(asked.zones.map(\.radius) == [31])
        }
    }
}

/// An actor in the way, which a push moves.
private final class StandingBody {
    var position = SIMD2<Float>(200, 0)
}

/// The avoid zones of the last path request.
private final class ZoneLog {
    var zones: [NavigationAvoidZone] = []
}
