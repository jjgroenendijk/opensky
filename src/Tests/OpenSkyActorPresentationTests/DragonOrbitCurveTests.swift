// The path of an orbit: which points of the circle it keeps, their order, and the curve from
// one to the next (docs/skyrim/world/dragon-package-flight.md#the-curve-of-an-orbit).

@testable import OpenSkyWorldInterface
import simd
import Testing

struct DragonOrbitCurveTests {
    /// The worked example: a dragon far south of the centre that faces north.
    private static let dragon = DragonLandingCurve.Start(
        feet: SIMD3(1000, -10000, 0), yaw: .pi / 2, pitch: 0
    )

    private static func goals(
        from feet: SIMD3<Float>, yaw: Float = .pi / 2, radius: Float = 4000,
        ground: (SIMD2<Float>) -> Float? = { _ in nil }
    ) -> [SIMD3<Float>] {
        DragonFlightWaypoints.orbit(
            from: (feet, yaw), around: .zero, radii: (radius, 400), ground: ground
        )
    }

    private static func path(speed: Float) -> [SIMD3<Float>] {
        DragonLandingCurve(radius: 400, turnRate: .pi / 2, speed: speed)
            .path(from: dragon, through: goals(from: dragon.feet)) { $0 }
    }

    /// The numbers of the page are whole, so a point may be half a unit off.
    private static func isNear(_ point: SIMD3<Float>, _ x: Float, _ y: Float) -> Bool {
        abs(point.x - x) < 0.52 && abs(point.y - y) < 0.52
    }

    @Test func theWorkedExampleHasEachPointOfThePage() {
        let expected: [SIMD2<Float>] = [
            SIMD2(1000, -9200), SIMD2(1177, -8420), SIMD2(1354, -7640), SIMD2(1530, -6859),
            SIMD2(1707, -6079), SIMD2(1884, -5299), SIMD2(2061, -4519), SIMD2(2351, -3236),
            SIMD2(2528, -2456), SIMD2(2212, -1721), SIMD2(1525, -1312), SIMD2(728, -1385),
            SIMD2(43, -1797), SIMD2(-643, -2209), SIMD2(-1329, -2621), SIMD2(-2351, -3236),
            SIMD2(-3037, -3648), SIMD2(-3834, -3579), SIMD2(-4438, -3054), SIMD2(-4618, -2275),
            SIMD2(-4437, -1495), SIMD2(-4257, -716), SIMD2(-4076, 63), SIMD2(-3804, 1236),
            SIMD2(-3624, 2015), SIMD2(-3019, 2540), SIMD2(-2299, 2888), SIMD2(-1579, 3236),
            SIMD2(-859, 3585), SIMD2(0, 4000), SIMD2(720, 4348), SIMD2(1508, 4207),
            SIMD2(2061, 3629), SIMD2(2532, 2983), SIMD2(3003, 2336), SIMD2(3804, 1236),
            SIMD2(4275, 589)
        ]
        let path = Self.path(speed: 2000)
        #expect(path.count == expected.count)
        for (point, wanted) in zip(path, expected) {
            #expect(Self.isNear(point, wanted.x, wanted.y), "\(point) is not \(wanted)")
        }
    }

    @Test func theWorkedExampleKeepsItsDistanceFromTheCentre() {
        let expected: [Float] = [
            9254, 8502, 7759, 7028, 6314, 5624, 4966, 4000, 3524, 2803, 2011, 1564, 1797, 2301,
            2939, 4000, 4747, 5245, 5387, 5148, 4682, 4316, 4077, 4000, 4146, 3946, 3692, 3601,
            3686, 4000, 4408, 4469, 4174, 3913, 3805, 4000, 4316
        ]
        let distances = Self.path(speed: 2000).map { simd_length($0) }
        #expect(distances.count == expected.count)
        for (distance, wanted) in zip(distances, expected) {
            #expect(abs(distance - wanted) < 0.52)
        }
    }

    /// A faster dragon turns less in a step, so its legs need steps away from their goals.
    /// Those steps do not count as steps that come no closer.
    @Test func aFasterDragonFliesALongerPath() {
        #expect(Self.path(speed: 7400).count == 78)
    }

    /// The 10 angles count from the dragon's heading, and every second one stays.
    @Test func theCircleKeepsEverySecondPoint() {
        let goals = Self.goals(from: Self.dragon.feet)
        #expect(goals.count == 5)
        #expect(goals.allSatisfy { abs(simd_length($0) - 4000) < 0.1 })
        #expect(Self.isNear(goals[0], 2351, -3236))
        #expect(Self.isNear(goals[1], -2351, -3236))
        #expect(Self.goals(from: .zero, radius: 1000).count == 2)
    }

    /// The mirrored start has its first point to the left, so the order is mirrored too.
    @Test func aFirstPointToTheLeftReversesTheOrder() {
        let far = Self.goals(from: SIMD3(-1000, -10000, 0))
        #expect(Self.isNear(far[0], -2351, -3236))
        #expect(Self.isNear(far[1], 2351, -3236))
        let near = Self.goals(from: SIMD3(4000, 0, 0))
        #expect(Self.isNear(near[0], 3804, 1236))
        #expect(Self.isNear(near[1], 0, 4000))
    }

    /// The height does not count in the choice of the first point.
    @Test func aHighDragonStartsAtTheSamePoint() {
        let low = Self.goals(from: SIMD3(1000, -10000, 0))
        #expect(Self.goals(from: SIMD3(1000, -10000, 9000)) == low)
        let near = Self.goals(from: SIMD3(4000, 0, 0))
        #expect(Self.goals(from: SIMD3(4000, 0, 9000)) == near)
    }

    /// The mean height counts all points of the circle, also those the path leaves out.
    @Test func everyPointIsAtLeastAsHighAsTheMeanOfTheCircle() {
        // One of the 10 points, at 36° and so not kept, lies over a hill.
        let goals = Self.goals(from: Self.dragon.feet) { point in
            simd_distance(point, SIMD2(2351, 3236)) < 10 ? 9600 : -400
        }
        #expect(goals.allSatisfy { abs($0.z - 1000) < 0.1 })
    }

    /// A leg that gives up is one point straight ahead, and the next leg starts from its goal.
    @Test func aLegThatGivesUpDoesNotEndThePath() {
        let stiff = DragonLandingCurve(radius: 400, turnRate: 0.000_01, speed: 2000)
        let path = stiff.path(
            from: DragonLandingCurve.Start(feet: .zero, yaw: 0, pitch: 0),
            through: [SIMD3(-4000, 0, 0), SIMD3(-8000, 0, 0)]
        ) { $0 }
        #expect(Self.isNear(path[0], 800, 0))
        #expect(Self.isNear(path[1], -4000, 0))
        // The heading carries over: from (800, 0) to (-4000, 0) is due west.
        #expect(Self.isNear(path[2], -4800, 0))
        #expect(path.suffix(2).first == SIMD3(-8000, 0, 0))
        #expect(Self.isNear(path[path.count - 1], -8800, 0))
    }

    /// Without a graph the dragon flies at cruise speed, with a synced one at run speed.
    @Test(arguments: [(nil, 31), (2000, 72)] as [(Float?, Int)])
    func theSpeedOfTheFlightShapesTheOrbit(synced: Float?, waypointsLeft: Int) {
        var settings = DragonFlightSettings.standard
        settings.flightRadius = 400
        var state = DragonFlightState(
            feet: Self.dragon.feet, yaw: Self.dragon.yaw, phase: .cruising
        )
        state.speed = settings.cruiseSpeed
        var travel = GraphRootTravel.zero
        travel.syncedSpeed = synced
        let flown = DragonFlightRules.step(
            (state, .circle(center: .zero, radius: 4000)), settings: settings,
            deltaTime: 1.0 / 30, heights: DragonFlightHeights(ground: { _ in -400 }),
            rootTravel: travel
        )
        // The first curve took 6 points.
        #expect(flown.state.waypoints.count == waypointsLeft)
        #expect(!flown.state.hasFlownLap)
    }

    @Test func theMotionIsTheSpeedAlongTheHeading() {
        var state = DragonFlightState(feet: .zero, yaw: .pi / 2, phase: .cruising)
        #expect(state.motion.velocity == .zero)
        state.speed = 300
        state.verticalSpeed = 400
        #expect(simd_distance(state.motion.velocity, SIMD3(0, 300, 400)) < 0.01)
    }
}
