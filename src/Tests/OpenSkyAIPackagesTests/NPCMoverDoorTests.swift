// The doors on a walker's way: the box ahead of it, the use of a closed door and the wait, and
// the new path at an open one. Rules: docs/skyrim/ai/navigation.md#doors-on-the-path.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCMoverDoorTests {
    private static let door = FormID(0x40)

    /// One door at an X on the way.
    @MainActor
    private final class Doorway {
        var place: Float? = 100
        var phase = NPCDoorPhase.closed
        var mayUse = true
        var tested: [SIMD3<Float>] = []
        var repaths = 0

        var hooks: NPCDoorHooks {
            NPCDoorHooks(
                doorIn: { [self] box in
                    tested.append(box.centre)
                    return place.map { abs($0 - box.centre.x) < 12 } == true ? door : nil
                },
                phase: { [self] _ in phase }, mayUse: { [self] _, _, _ in mayUse }
            )
        }

        func world(
            finds path: @escaping (NavigationPathQuery) -> NavigationPathResult = { query in
                .path(NPCMovementRuntimeTests.path(waypoints: [query.target], target: query.target))
            }
        ) -> NPCMovementWorld {
            var world = NPCMovementRuntimeTests.world(repath: { [self] query in
                repaths += 1
                return path(query)
            })
            world.doors = hooks
            return world
        }
    }

    private static func actor(_ index: UInt32) -> ReferenceKey {
        .plugin(name: "movement.esm", objectID: index)
    }

    private static func walk(
        to x: Float = 300, actors: Int = 1, configure: (inout NPCMoveStart) -> Void = { _ in }
    ) -> NPCMovementRuntime {
        var runtime = NPCMovementRuntime()
        for index in 0 ..< actors {
            let y = Float(index) * 500
            let goal = SIMD3(x, y, 0)
            var start = NPCMovementRuntimeTests.start(
                actor: actor(UInt32(index + 1)),
                path: NPCMovementRuntimeTests.path(waypoints: [goal], target: goal),
                at: SIMD3(0, y, 0)
            )
            configure(&start)
            let started = runtime.start(start)
            #expect(started)
        }
        return runtime
    }

    private static func feet(_ runtime: NPCMovementRuntime) -> Float {
        runtime.readouts().first?.feetPosition.x ?? .nan
    }

    @Test func theBoxSitsAheadByTheBrakingDistanceAndHalfTheLength() throws {
        #expect(NPCDoorBox.brakingDistance(speed: 100, deceleration: 250) == 20)
        #expect(NPCDoorBox.brakingDistance(speed: 100, deceleration: 5) == 0)
        let bend: [SIMD3<Float>] = [.zero, SIMD3(10, 0, 0), SIMD3(10, 50, 0)]
        let place = try #require(NPCDoorBox.place(along: bend, at: 30))
        #expect(place.point == SIMD3(10, 20, 0))
        #expect(place.direction == SIMD2(0, 50))
        #expect(NPCDoorBox.place(along: bend, at: 500)?.point == SIMD3(10, 50, 0))
        #expect(NPCDoorBox.place(along: [.zero], at: 5) == nil)

        func box(to x: Float) throws -> OrientedCube {
            var start = NPCMovementRuntimeTests.start(
                actor: Self.actor(1), path: NPCMovementRuntimeTests.path(
                    waypoints: [SIMD3(x, 0, 0)], target: SIMD3(x, 0, 0)
                )
            )
            start.halfSize = SIMD2(20, 30)
            start.boxHeight = 100
            return try #require(NPCMover(start: start).doorBox)
        }
        let ahead = try box(to: 400)
        #expect(abs(ahead.centre.x - 30) < 0.01)
        #expect(abs(ahead.halfEdge - 0.4 * 40 / Float(3).squareRoot()) < 0.001)
        #expect(abs(ahead.centre.z - ahead.halfEdge - 25) < 0.01)
        #expect(abs(ahead.yaw - .pi / 4) < 0.001)
        #expect(try abs(box(to: 25).centre.x - 25) < 0.01, "never past the end of the path")
    }

    /// The walker orders the door once, stands with its facing while the door opens, and
    /// goes on afterwards. A race that slows down in time comes to rest the same way.
    @Test(arguments: [false, true])
    func aClosedDoorIsUsedAndWaitedFor(slowsDown: Bool) {
        let doorway = Doorway()
        var runtime = Self.walk()
        var world = doorway.world()
        if slowsDown {
            var speeds = ActorMovementSpeeds()
            speeds.ramp = MovementRamp(
                accelerationTime: 0.25, decelerationTime: 0.25, angularAccelerationTime: 0.25
            )
            world.movementSpeeds = { _ in speeds }
        }
        var orders: [(actor: ReferenceKey, door: FormID)] = []
        for _ in 0 ..< 200 where orders.isEmpty {
            runtime.advance(by: 0.02, world: world)
            orders = runtime.takeDoorOrders()
        }
        #expect(orders.map(\.door) == [Self.door])
        #expect(orders.map(\.actor) == [Self.actor(1)])
        #expect(runtime.takeDoorOrders().isEmpty)

        doorway.phase = .opening
        for _ in 0 ..< 100 {
            runtime.advance(by: 0.02, world: world)
        }
        let rest = Self.feet(runtime)
        for _ in 0 ..< 50 {
            runtime.advance(by: 0.02, world: world)
        }
        #expect(abs(Self.feet(runtime) - rest) < 0.01)
        #expect(rest < 100)
        #expect(runtime.takeDoorOrders().isEmpty)

        doorway.place = nil
        doorway.phase = .open
        for _ in 0 ..< 600 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.02, world: world)
        }
        #expect(runtime.readouts().first?.state == .arrived)
        #expect(doorway.repaths == 0)
    }

    /// A door that is still closed after the use is used again.
    @Test func aDoorThatStaysClosedIsUsedAgain() {
        let doorway = Doorway()
        var runtime = Self.walk()
        var orders = 0
        for _ in 0 ..< 100 {
            runtime.advance(by: 0.02, world: doorway.world())
            orders += runtime.takeDoorOrders().count
        }
        #expect(orders > 1)
    }

    /// The walker goes on, and only the stuck check could end its walk.
    @Test(arguments: [true, false])
    func aRefusedDoorStaysClosed(opensDoors: Bool) {
        let doorway = Doorway()
        doorway.mayUse = !opensDoors
        var runtime = Self.walk { $0.opensDoors = opensDoors }
        for _ in 0 ..< 600 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.02, world: doorway.world())
        }
        #expect(runtime.takeDoorOrders().isEmpty)
        #expect(runtime.readouts().first?.state == .arrived)
        #expect(Self.feet(runtime) > 200)
    }

    /// Within its goal radius a walker that cannot use the door has arrived.
    @Test func aRefusedDoorNearTheGoalEndsTheWalk() {
        let doorway = Doorway()
        doorway.mayUse = false
        var runtime = Self.walk(to: 150) { $0.goalRadius = 120 }
        for _ in 0 ..< 600 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.02, world: doorway.world())
        }
        #expect(runtime.readouts().first?.state == .arrived)
        #expect(Self.feet(runtime) < 110)
    }

    @Test func anOpenDoorAsksForANewPath() {
        let doorway = Doorway()
        doorway.phase = .open
        var runtime = Self.walk()
        for _ in 0 ..< 600 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.02, world: doorway.world())
        }
        #expect(doorway.repaths > 1, "at every test")
        #expect(runtime.readouts().first?.state == .arrived)

        var lost = Self.walk()
        for _ in 0 ..< 600 where lost.activeMoverCount > 0 {
            lost.advance(by: 0.02, world: doorway.world(finds: { _ in .miss(.disconnected) }))
        }
        #expect(lost.readouts().first?.state == .gaveUp)
    }

    @Test func atMostTwoBoxesAreTestedInAFrame() {
        let doorway = Doorway()
        doorway.place = nil
        var runtime = Self.walk(actors: 3)
        var seen: [Int] = []
        for _ in 0 ..< 3 {
            doorway.tested = []
            runtime.advance(by: 0.02, world: doorway.world())
            #expect(doorway.tested.count == 2)
            seen += doorway.tested.map { Int(($0.y / 500).rounded()) }
        }
        #expect(seen.sorted() == [0, 0, 1, 1, 2, 2], "they take turns")
    }

    @Test func aWalkerOnAStaticPathLooksForNoDoor() {
        let doorway = Doorway()
        var runtime = Self.walk { $0.followsStaticPath = true }
        for _ in 0 ..< 20 {
            runtime.advance(by: 0.02, world: doorway.world())
        }
        #expect(doorway.tested.isEmpty)
    }
}
