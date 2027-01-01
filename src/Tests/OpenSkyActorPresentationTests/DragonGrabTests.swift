// A dragon that catches its target in flight, from the path to the end of the clips
// (docs/skyrim/world/dragon-grab.md).

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyFormatsESM
@testable import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct DragonGrabTests {
    private typealias Names = DragonFlightGraphNames

    private static let dragon = ReferenceKey.generated(7)
    private static let victim = ReferenceKey.generated(8)
    private static let feet = SIMD3<Float>(20000, 0, 0)
    private static let aim = SIMD3<Float>(20000, 0, 90)

    nonisolated static func clip(
        _ event: String, _ travel: SIMD3<Float>, id: UInt32
    ) -> DragonSequenceClip {
        DragonSequenceClip(
            clip: DragonLandingClip(event: event, travel: travel, seconds: 1),
            idle: ResolvedFormID(plugin: "Test.esm", objectID: id)
        )
    }

    nonisolated static let clips = [
        clip("Enter", SIMD3(0, 1534, -1533), id: 1),
        clip("Action", SIMD3(0, 2558, 2048), id: 2),
        clip("Exit", SIMD3(0, 2048, 2996), id: 3)
    ]

    private func setUp(
        phase: DragonFlightPhase = .cruising, grab: PackageGrab? = PackageGrab(target: victim)
    ) -> (DragonFlightCoordinator, FakeDragonFlightWorld) {
        let world = FakeDragonFlightWorld()
        var candidate = DragonFlightCandidate(key: Self.dragon, feet: .zero, yaw: 0)
        candidate.packageFlight = grab.map(PackageFlightTarget.grab)
        candidate.flightRadius = 400
        world.candidates = [candidate]
        world.grab.target = DragonGrabTarget(feet: Self.feet, aim: Self.aim)
        world.grab.clips = DragonGrabClips(Self.clips)
        let flight = DragonFlightCoordinator(world: world)
        flight.attached = [Self.dragon]
        if phase != .grounded {
            flight.flights[Self.dragon] = DragonFlightState(
                feet: SIMD3(0, 0, 3000), yaw: 0, phase: phase
            )
        }
        return (flight, world)
    }

    private func tick(_ flight: DragonFlightCoordinator, seconds: Float = 1.0 / 30) {
        for _ in 0 ..< max(Int(seconds * 30), 1) {
            flight.tick(deltaTime: 1.0 / 30)
        }
    }

    /// Ticks until the approach clip starts.
    private func arrive(
        _ change: (FakeDragonFlightWorld) -> Void = { _ in }
    ) -> (DragonFlightCoordinator, FakeDragonFlightWorld) {
        let (flight, world) = setUp()
        tick(flight)
        change(world)
        for _ in 0 ..< 1200 where flight.phase(of: Self.dragon) != .acting {
            tick(flight)
        }
        return (flight, world)
    }

    private func inputs(_ flight: DragonFlightCoordinator) throws
        -> [String: BehaviorVariableValue]
    {
        let state = try #require(flight.flights[Self.dragon])
        return Dictionary(
            uniqueKeysWithValues: Names.inputs(state, settings: flight.settings)
                .map { ($0.name, $0.value) }
        )
    }

    @Test func itFliesToTheStartOfTheApproachClipAndPlaysIt() throws {
        let (flight, world) = arrive()
        #expect(flight.phase(of: Self.dragon) == .acting)
        #expect(flight.phase(of: Self.dragon).rawValue == 6)
        #expect(world.raised == ["Enter"])
        let state = try #require(flight.flights[Self.dragon])
        #expect(simd_distance(state.feet, Self.aim - SIMD3(1534, 0, -1533)) < 400)
        #expect(state.grabPlace?.point == Self.feet)
        let inputs = try inputs(flight)
        #expect(inputs[Names.targetSpeed] == .real(flight.settings.runSpeed))
        #expect(inputs[Names.hasTweenSpeed] == .bool(false))
        #expect(inputs[Names.distanceToGoal] == nil)
        #expect(inputs[Names.tweenPosition] == .quad(SIMD4(Self.feet, 0)))
        #expect(flight.grabTargets == [Self.dragon: Self.victim])
    }

    @Test func thePathHasTheSpeedOfTheClip() throws {
        let (flight, world) = setUp()
        tick(flight)
        #expect(world.raised.isEmpty)
        let inputs = try inputs(flight)
        #expect(inputs[Names.hasTweenSpeed] == .bool(true))
        #expect(inputs[Names.tweenSpeed] == .real(1534))
    }

    /// The path stays as it was planned; a missing target leaves the aim.
    @Test func aTargetThatIsGoneAtTheArrivalLeavesTheAim() {
        let (flight, _) = arrive { $0.grab.target = nil }
        let place = flight.flights[Self.dragon]?.grabPlace
        #expect(place?.point == Self.aim)
        #expect(place.map { abs($0.yaw) < 0.001 } == true)
    }

    @Test func theApproachClipFollowsTheTarget() {
        let (flight, world) = arrive()
        let moved = Self.aim + SIMD3(100, 50, 0)
        world.grab.target = DragonGrabTarget(feet: Self.feet, aim: moved)
        tick(flight)
        #expect(flight.flights[Self.dragon]?.grabPlace?.point == Self.feet, "it does not bend yet")
        world.grab.isTweening = true
        tick(flight)
        #expect(flight.flights[Self.dragon]?.grabPlace?.point == moved)
        flight.handle(Names.actionEntryEnd, from: Self.dragon)
        world.grab.target = DragonGrabTarget(feet: Self.feet, aim: Self.aim)
        tick(flight)
        #expect(flight.flights[Self.dragon]?.grabPlace?.point == moved, "only the approach clip")
    }

    @Test(arguments: [(false, "Action"), (true, "Exit")])
    func theConditionsPickTheClipAfterTheApproach(fails: Bool, event: String) {
        let (flight, world) = arrive()
        world.grab.failingIdles = fails ? [Self.clips[1].idle] : []
        flight.handle(Names.actionEntryEnd, from: Self.dragon)
        #expect(world.raised == ["Enter", event])
        flight.handle(Names.actionEntryEnd, from: Self.dragon)
        #expect(world.raised.count == 2, "only once")
    }

    @Test func theTargetDiesHangsAndFalls() {
        let (flight, world) = arrive()
        flight.handle(Names.actionEntryEnd, from: Self.dragon)
        flight.handle("FlightActionGrab.NPC RLegFoot", from: Self.dragon)
        #expect(world.grab.log == ["seize \(Self.victim)"])
        #expect(world.grab.node == "NPC RLegFoot")
        tick(flight)
        #expect(world.grab.carries == 2)
        #expect(flight.holdsDeath(of: Self.dragon))
        flight.handle("FlightActionRelease.NPC RLegFoot", from: Self.dragon)
        #expect(world.grab.log.last == "release \(Self.victim)")
        tick(flight)
        #expect(world.grab.carries == 2)
        #expect(world.reachedPackageTargets.isEmpty)
        flight.handle(Names.cruising, from: Self.dragon)
        #expect(world.reachedPackageTargets == [Self.dragon])
        #expect(flight.grabTargets.isEmpty)
        tick(flight, seconds: 1)
        #expect(flight.phase(of: Self.dragon) == .cruising, "it flies on")
        #expect(world.raised == ["Enter", "Action"], "one grab for one order")
    }

    @Test func aGrabWhoseTargetIsGoneAfterTheClipsDoesNotSucceed() {
        let (flight, world) = arrive()
        world.grab.target = nil
        flight.handle(Names.cruising, from: Self.dragon)
        #expect(world.reachedPackageTargets.isEmpty)
    }

    /// Another order in the middle of the clips: their events no longer undo the joint.
    @Test func anotherOrderLeavesTheJoint() {
        let (flight, world) = arrive()
        flight.handle("FlightActionGrab.Foot", from: Self.dragon)
        world.candidates[0].packageFlight = .point(.zero)
        tick(flight)
        flight.handle("FlightActionRelease.Foot", from: Self.dragon)
        #expect(world.grab.log == ["seize \(Self.victim)"])
        tick(flight)
        #expect(world.grab.carries == 3)
        world.candidates = []
        tick(flight)
        #expect(world.grab.log.last == "release \(Self.victim)", "its 3D is gone")
    }

    @Test func withoutAPathItFliesStraightOnAndAsksAgain() throws {
        let (flight, world) = setUp()
        world.grab.clips = nil
        tick(flight, seconds: 2)
        let state = try #require(flight.flights[Self.dragon])
        #expect(state.phase == .cruising)
        #expect(state.feet.x > 1000)
        #expect(abs(state.feet.y) < 0.1)
        #expect(state.feet.z == 3000)
        world.grab.clips = DragonGrabClips(Self.clips)
        tick(flight)
        #expect(flight.flights[Self.dragon]?.grabClipSpeed == 1534)
    }

    @Test func aHoverIsNotEndedForAGrab() {
        let (flight, world) = setUp(phase: .hovering)
        tick(flight)
        #expect(flight.phase(of: Self.dragon) == .hovering)
        #expect(flight.flights[Self.dragon]?.followsTweenPath == true)
        #expect(world.raised.isEmpty)
    }

    @Test func aDragonOnTheGroundTakesOffFirst() {
        let (flight, world) = setUp(phase: .grounded)
        tick(flight)
        #expect(world.raised == ["TakeOff"])
        tick(flight, seconds: 6)
        #expect(flight.phase(of: Self.dragon) == .cruising)
        #expect(flight.flights[Self.dragon]?.grabClipSpeed == 1534)
    }

    /// docs/skyrim/world/dragon-package-flight.md#the-place-set-up
    @Test func aNewlyLoadedDragonStartsAboveItsTarget() {
        let (flight, world) = setUp(phase: .grounded)
        flight.attached = []
        tick(flight)
        #expect(world.raised == [Names.cruiseStart], "no take-off clip")
        #expect(flight.phase(of: Self.dragon) == .cruising)
        #expect(flight.flights[Self.dragon].map { $0.feet.z > 900 && $0.feet.x > 19900 } == true)
    }

    @Test func aForcedGrabComesBeforeTheFightAndEnds() {
        let (flight, world) = setUp(grab: nil)
        world.candidates[0].fight = .air
        world.candidates[0].target = .zero
        flight.orderGrab(of: Self.victim, for: Self.dragon)
        for _ in 0 ..< 1200 where flight.phase(of: Self.dragon) != .acting {
            tick(flight)
        }
        #expect(world.raised == ["Enter"])
        flight.handle(Names.cruising, from: Self.dragon)
        #expect(world.reachedPackageTargets.isEmpty, "the package asked for nothing")
        tick(flight)
        tick(flight)
        #expect(flight.grabTargets.isEmpty)
        #expect(flight.grabOrders.isEmpty)
    }

    @Test func aForcedGrabOfADeadTargetEndsAtOnce() {
        let (flight, world) = setUp(grab: nil)
        world.grab.target = DragonGrabTarget(feet: Self.feet, aim: Self.aim, isDown: true)
        flight.orderGrab(of: Self.victim, for: Self.dragon)
        tick(flight)
        #expect(flight.grabOrders.isEmpty)
        flight.orderGrab(of: Self.victim, for: Self.dragon)
        flight.order(.land, for: Self.dragon)
        #expect(flight.grabOrders.isEmpty, "a later order takes its place")
    }
}
