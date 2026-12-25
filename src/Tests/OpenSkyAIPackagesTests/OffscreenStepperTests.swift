// The cheap version of each procedure at the Middle-low and Low process levels
// (docs/skyrim/ai/ai-process-levels.md#procedures-by-level).

@testable import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

/// One actor of a cell that is not loaded, with one procedure.
@MainActor
struct OffscreenBench {
    static let actor = PackageRuntimeFixture.key(0x500)
    static let thing = PackageRuntimeFixture.key(0x701)
    static let other = PackageRuntimeFixture.key(0x702)

    let world = FakePackageWorld()
    var here = Self.outside(0)
    var walk: OffscreenWalk?
    private(set) var kind = OffscreenStep.Kind.stays
    var objectLists: [Int8: [PackageFind]] = [:]
    private(set) var machine: PackageProcedureMachine
    let leaf: PackageProcedureLeaf
    let values: [Int8: Package.DataValue]

    static func outside(_ x: Float, near kind: PackagePlaceReference.Kind? = nil)
        -> OffscreenPlace
    {
        let point = SIMD3<Float>(x, 0, 0)
        var place = OffscreenPlace(
            location: .exterior(CellCoordinate(containing: point)), worldspace: "Tamriel",
            point: point
        )
        place.reference = kind.map { PackagePlaceReference(key: thing, kind: $0) }
        return place
    }

    static let room = OffscreenPlace(
        location: .interior(FormID(0x900)), worldspace: nil, point: .zero
    )

    static func near(_ id: UInt32, radius: Int32 = 0) -> Package.DataValue {
        .location(Package.Location(rawKind: 0, value: id, radius: radius))
    }

    static func target(_ id: UInt32, kind: Int32 = 0) -> Package.DataValue {
        .target(Package.Target(rawKind: kind, value: id, countOrDistance: 0))
    }

    init(
        _ kind: PackageProcedureKind,
        _ inputs: [Package.DataValue?],
        place: OffscreenPlace? = nil
    ) {
        leaf = PackageProcedureLeaf(
            node: 0, kind: kind,
            inputIndexes: inputs.indices.map { inputs[$0] == nil ? nil : Int8($0) }
        )
        values = Dictionary(uniqueKeysWithValues: inputs.enumerated().compactMap { index, value in
            value.map { (Int8(index), $0) }
        })
        machine = PackageProcedureMachine(setup: PackageProcedureSetup(kind: kind, center: .zero))
        if let place {
            world.offscreenPlaces[0x701] = place
            world.offscreenTargets[Self.thing] = OffscreenTarget(place: place)
        }
    }

    private var session: OffscreenTreeSession {
        OffscreenTreeSession(
            world: world,
            actor: OffscreenActor(key: Self.actor, base: FormID(0x600), place: here),
            start: Self.outside(0), values: values, seed: 1, translation: nil,
            clock: GameClock(hour: 9), context: ConditionContext()
        )
    }

    /// Tests the conditions of a branch at 09:00.
    func passes(_ conditions: [Condition]) -> Bool {
        var session = session
        session.context.functions = .standard
        return session.passes(conditions)
    }

    /// Reads the inputs, as the start of a procedure does.
    mutating func start() {
        machine = PackageProcedureMachine(
            setup: session.setup(for: leaf, objectLists: objectLists).setup
        )
    }

    /// One update after `elapsed` real seconds. The actor walks 100 units a second.
    @discardableResult
    mutating func update(
        after elapsed: Float = 1, skip: PackageTimeSkip? = nil
    ) -> OffscreenEnd? {
        var stepper = OffscreenStepper(
            world: world, session: session, elapsed: elapsed, speed: 100, walk: walk, skip: skip
        )
        stepper.objectLists = objectLists
        stepper.flightSpeed = world.offscreenFlightSpeed(of: session.actor, runs: false)
        let end = stepper.step(&machine, leaf: leaf)
        kind = stepper.stepKind
        here = stepper.here
        var next = stepper.keepsWalk ? stepper.walk : nil
        if let goal = next?.goal, next?.path == .wanted {
            next?.path = world.offscreenPath(of: session.actor, to: goal)
                .map { .points($0) } ?? .noRoute
        }
        walk = next
        return end
    }

    mutating func start(at place: OffscreenPlace) {
        here = place
        start()
    }
}

@MainActor
struct OffscreenStepperTests {
    private typealias Bench = OffscreenBench

    @Test func aTravelWalksAndEndsInItsPlace() {
        var marker = Bench.outside(300, near: .marker)
        marker.heading = 1
        var bench = Bench(.travel, [Bench.near(0x701)], place: marker)
        bench.start()
        #expect(bench.update() == nil)
        #expect(bench.here == Bench.outside(0), "the path comes first")
        #expect(bench.update() == nil)
        #expect(bench.here.point.x == 100)
        #expect(bench.update(after: 5) == nil)
        #expect(abs(bench.here.point.x - 250) < 1, "a marker's radius is 50")
        #expect(bench.update() == .success)
        #expect(bench.here.heading == 1)
    }

    /// Function 18 is `GetCurrentTime`; comparison 3 is "at least".
    @Test func aBranchTestsTheClockOfItsUpdate() throws {
        let bench = Bench(.travel, [Bench.near(0x701)])
        let since: (Float) throws -> Condition = {
            try ConditionEvaluatorFixture.comparing(functionIndex: 18, 3, $0)
        }
        #expect(try bench.passes([since(8)]))
        #expect(try !bench.passes([since(8), since(10)]))
    }

    @Test func aTravelWithoutItsReferenceWaitsForIt() {
        var bench = Bench(.travel, [Bench.near(0x799)])
        bench.start()
        #expect(bench.update() == .failure)
        var start = Bench(.travel, [.location(Package.Location(rawKind: 2, value: 0, radius: 0))])
        start.start(at: Bench.outside(90))
        #expect(start.update() == .success, "within 100 units of the package's start")
        var here = Bench(.travel, [.location(Package.Location(rawKind: 12, value: 0, radius: 5))])
        here.start(at: Bench.outside(500))
        #expect(here.update() == .success)
    }

    /// Without a route the actor stays and asks again; off the navmesh it is put there.
    @Test func aTravelWithoutARouteStaysAndOneOffTheNavmeshJumps() {
        var bench = Bench(
            .travel, [Bench.near(0x701)], place: Bench.outside(900, near: .other)
        )
        bench.world.hasOffscreenRoute = false
        bench.start()
        for _ in 0 ..< 3 {
            #expect(bench.update() == nil)
        }
        #expect(bench.world.offscreenPathGoals.count == 3)
        #expect(bench.here == Bench.outside(0))

        bench.world.hasNavmesh = false
        #expect(bench.update() == nil)
        #expect(bench.here.point.x == 900)

        bench.start(at: Bench.room)
        #expect(bench.update() == nil)
        #expect(bench.here == Bench.room, "never indoors")
        bench.start(at: Bench.outside(0))
        bench.world.flies = true
        #expect(bench.update() == nil)
        #expect(bench.here == Bench.outside(0), "never in flight")
    }

    @Test func aSandboxOutsideItsPlaceIsPutBackOrWalks() {
        var bench = Bench(
            .sandbox, [Bench.near(0x701, radius: 200)], place: Bench.outside(1000, near: .other)
        )
        bench.world.offscreenLoaded = true
        bench.start()
        #expect(bench.update() == nil)
        #expect(bench.update() == nil)
        #expect(bench.here.point.x == 100, "a loaded centre is walked to")
        bench.world.offscreenLoaded = false
        #expect(bench.update() == nil)
        #expect(bench.here.point.x == 1000, "the same cell, and not loaded")
        #expect(bench.update() == nil)
        #expect(bench.here.point.x == 1000)

        bench.start(at: Bench.outside(5000))
        bench.update()
        bench.update()
        #expect(bench.here.point.x == 4900, "another cell")
    }

    @Test func aWandererAndACasterOnlyGoToTheirPlace() {
        for kind in [PackageProcedureKind.wander, .useWeapon, .shout, .useMagic] {
            var bench = Bench(
                kind, [Bench.near(0x701)], place: Bench.outside(300, near: .other)
            )
            bench.start()
            for _ in 0 ..< 5 {
                #expect(bench.update() == nil)
            }
            #expect(abs(bench.here.point.x - 200) < 1)
            #expect(bench.world.actions.isEmpty)
        }
        var magic = Bench(.useMagic, [Bench.near(0x799)])
        magic.start()
        #expect(magic.update() == .failure)
        var weapon = Bench(.useWeapon, [Bench.near(0x799)])
        weapon.start()
        #expect(weapon.update() == nil)
        var hold = Bench(.holdPosition, [Bench.near(0x799)])
        hold.start()
        #expect(hold.update() == .failure)
    }

    @Test func aMealTakesNoTimeAndNeedsAFood() {
        for (food, creates, end) in [
            (Bench.target(0x40, kind: 1), 1, OffscreenEnd.success),
            (Bench.target(0x40), 1, .failure), (Bench.target(15, kind: 2), 0, .success)
        ] {
            var bench = Bench(.eat, [food, .boolean(creates == 1)])
            bench.start()
            #expect(bench.update() == end)
            #expect(bench.world.actions.isEmpty)
        }
    }

    /// Updates 2.7 s apart end a wait of 10 s at the fourth one after its start.
    @Test func aWaitCountsTheTimeBetweenUpdates() {
        var bench = Bench(.wait, [.float(10)])
        bench.start()
        let ends = (0 ..< 5).map { _ in bench.update(after: 2.7) }
        #expect(ends == [nil, nil, nil, nil, .success])
        var forever = Bench(.wait, [.float(0)])
        forever.start()
        #expect(forever.update(after: 1000) == nil)
        #expect(forever.update(after: 1000) == nil)
    }

    @Test func aFleeEndsInItsPlaceOrWithoutOne() {
        var bench = Bench(
            .flee, [nil, Bench.near(0x701)], place: Bench.outside(150, near: .other)
        )
        bench.start()
        #expect(bench.update() == nil)
        #expect(bench.update() == nil)
        #expect(bench.update() == .success)
        var lost = Bench(.flee, [nil, nil])
        lost.start()
        #expect(lost.update() == .success)
    }

    // MARK: - Patrols

    private static func patrol(repeats: Bool) -> OffscreenBench {
        var bench = Bench(.patrol, [Bench.target(0x701), .float(0), .boolean(repeats)])
        bench.world.offscreenStops = [
            OffscreenPatrolStop(place: Bench.outside(0)),
            OffscreenPatrolStop(place: Bench.outside(100), seconds: 2),
            OffscreenPatrolStop(place: Bench.outside(300))
        ]
        bench.start()
        return bench
    }

    /// It waits at the second marker, and the time left over goes into the next walk.
    @Test func aPatrolWalksItsMarkersAndWaits() {
        var bench = Self.patrol(repeats: false)
        #expect(bench.update() == nil)
        #expect(bench.update() == nil)
        #expect(abs(bench.here.point.x - 65) < 1, "35 units from the marker")
        #expect(bench.update(after: 1) == nil)
        #expect(abs(bench.here.point.x - 65) < 1)
        #expect(bench.update(after: 2) == nil)
        #expect(bench.update(after: 10) == .success)
        #expect(abs(bench.here.point.x - 265) < 1)
    }

    @Test func aRepeatingPatrolTurnsRoundAndOneWithoutMarkersFails() {
        var bench = Self.patrol(repeats: true)
        var turns = 0
        for _ in 0 ..< 24 {
            let before = bench.machine.walksBack
            #expect(bench.update(after: 2) == nil)
            turns += bench.machine.walksBack == before ? 0 : 1
        }
        #expect(turns >= 2, "there and back")
        var lost = Bench(.patrol, [Bench.target(0x799)])
        lost.start()
        #expect(lost.update() == .failure)
    }
}
