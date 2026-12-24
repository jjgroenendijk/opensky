// The trip of a loaded actor through a load door: the activate action, the use, the fade, and
// the move. Rules: docs/skyrim/ai/npc-door-travel.md#at-the-door.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyNavigation
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCDoorTripsTests {
    private static let door = FormID(0xA00)
    private static let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
    private static let other = ReferenceKey.plugin(name: "movement.esm", objectID: 2)

    /// The session side of a trip, with a log of what the trips asked for.
    @MainActor
    private final class Session {
        var trips = NPCDoorTrips()
        var isAutomatic = false
        var actionSeconds: Float? = 1
        var hasBody = true
        var isOpening = false
        var log: [String] = []
        var ends: [ReferenceKey: () -> Void] = [:]

        private func number(_ key: ReferenceKey) -> Int {
            key == NPCDoorTripsTests.actor ? 1 : 2
        }

        private var hooks: NPCDoorTripHooks {
            NPCDoorTripHooks(
                isAutomatic: { [self] _ in isAutomatic },
                act: { [self] actor, _ in
                    log.append("act \(number(actor))")
                    return actionSeconds
                },
                use: { [self] actor, _ in log.append("use \(number(actor))") },
                fadeOut: { [self] actor, end in
                    log.append("fade \(number(actor))")
                    ends[actor] = end
                    return hasBody
                },
                fadeBackIn: { [self] in log.append("back \(number($0))") },
                leaderRoom: { _, _ in nil }
            )
        }

        /// One update of 0.5 s. Returns the actors that move.
        func step(_ approaches: [NPCLoadDoorApproach]) -> [ReferenceKey] {
            let frame = NPCDoorTripFrame(
                hooks: hooks, isOpening: { [self] _ in isOpening },
                onFaded: { [self] in trips.faded($0) }
            )
            return trips.advance(approaches, by: 0.5, frame: frame).map(\.actor)
        }
    }

    private static func approach(
        _ actor: ReferenceKey = actor, door: FormID = door, distance: Float = 0
    ) -> NPCLoadDoorApproach {
        NPCLoadDoorApproach(
            actor: actor, door: door, distance: distance, separation: distance,
            isAtDoor: distance == 0
        )
    }

    @Test func aWalkerActsThenUsesTheDoorThenFadesThenMoves() {
        let session = Session()
        #expect(session.step([Self.approach(distance: 100)]).isEmpty)
        #expect(session.log.isEmpty, "not at the door")
        for _ in 0 ..< 3 {
            #expect(session.step([Self.approach()]).isEmpty)
        }
        #expect(session.log == ["act 1"])
        #expect(session.step([Self.approach()]).isEmpty)
        #expect(session.log == ["act 1", "use 1", "fade 1"], "the clip ended without its event")
        #expect(session.step([Self.approach()]).isEmpty)
        session.ends[Self.actor]?()
        #expect(session.step([Self.approach()]) == [Self.actor])
        #expect(session.trips.trips.isEmpty)
    }

    @Test func theDoneEventUsesTheDoorBeforeTheClipEnds() {
        let session = Session()
        session.actionSeconds = 60
        session.trips.activationDone(Self.actor)
        _ = session.step([Self.approach()])
        session.trips.activationDone(Self.actor)
        _ = session.step([Self.approach()])
        #expect(session.log == ["act 1", "use 1", "fade 1"])
        // A late event of the same clip changes nothing.
        session.trips.activationDone(Self.actor)
        _ = session.step([Self.approach()])
        #expect(session.log.count == 3)
    }

    /// A creature has no idle for the action, and a body that is not drawn has no fade.
    @Test func withoutAnActionTheDoorIsUsedAtOnce() {
        let session = Session()
        session.actionSeconds = nil
        session.hasBody = false
        #expect(session.step([Self.approach()]).isEmpty)
        #expect(session.log == ["act 1", "use 1", "fade 1"])
        #expect(session.step([Self.approach()]) == [Self.actor])
    }

    @Test func anAutomaticDoorFadesFrom150UnitsWithoutAUse() {
        let session = Session()
        session.isAutomatic = true
        _ = session.step([Self.approach(distance: 151)])
        #expect(session.log.isEmpty)
        _ = session.step([Self.approach(distance: 150)])
        #expect(session.log == ["fade 1"])
    }

    /// When the opening ends, another actor within 250 units uses the door without the action.
    @Test(arguments: [(Float(250), ["use 2", "fade 2"]), (Float(251), [])])
    func aSecondActorNearTheOpenedDoorUsesIt(distance: Float, expected: [String]) {
        let session = Session()
        session.actionSeconds = nil
        session.isOpening = true
        let both = [Self.approach(), Self.approach(Self.other, distance: distance)]
        _ = session.step(both)
        _ = session.step(both)
        session.log = []
        session.isOpening = false
        _ = session.step(both)
        #expect(session.log == expected)
    }

    @Test(arguments: [nil, FormID(0xB00)])
    func anActorThatTurnsAwayFadesInAndStays(next: FormID?) {
        let session = Session()
        session.actionSeconds = nil
        _ = session.step([Self.approach()])
        session.log = []
        let approaches = next.map { [Self.approach(door: $0, distance: 900)] } ?? []
        #expect(session.step(approaches).isEmpty)
        #expect(session.log == ["back 1"])
        session.ends[Self.actor]?()
        #expect(session.step(approaches).isEmpty)
        #expect(session.trips.trips.isEmpty)
    }

    private static func room(_ radius: Float, _ followers: [Float]) -> NPCLeaderRoom? {
        NPCLeaderRoom(radius: radius, followers: followers, heading: .pi / 2)
    }

    @Test func aLeaderLeavesTheRoomItsFollowersNeed() {
        #expect(Self.room(20, []) == nil)
        #expect(Self.room(20, [20, 20])?.distance == 100)
        #expect(Self.room(0, [-10]) == nil)
    }

    /// A wall at 110 stops the leader at 90, one at 15 leaves it on the arrival point.
    @Test(arguments: [(Float(500), Float(100)), (110, 90), (60, 40), (15, 0)])
    func withoutAPathALeaderStopsBeforeAWall(wall: Float, expected: Float) throws {
        let room = try #require(Self.room(20, [20, 20]))
        let point = room.point(from: .zero) { _, end in
            NPCClearLine(end: SIMD3(min(end.x, wall), 0, 0), isClear: end.x <= wall)
        }
        #expect(abs(point.x - expected) < 0.01)
        #expect(room.point(from: .zero) { _, _ in nil } == .zero)
    }
}

/// The walker's side: it stands at the door until the trip moves it.
@MainActor
struct NPCMoverLoadDoorTests {
    private static let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
    private static let door = FormID(0xA00)

    /// A walk from 0 to a door at 40, whose far side is at 1000, and on to `end`.
    private static func walk(end: Float = 1200) -> NPCMovementRuntime {
        var start = NPCMovementRuntimeTests.start(actor: actor, path: NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(40, 0, 0), SIMD3(1000, 0, 0), SIMD3(end, 0, 0)],
            target: SIMD3(end, 0, 0),
            door: NavigationDoorCrossing(door: door, waypointIndex: 0)
        ))
        start.waitsAtLoadDoors = true
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)
        return runtime
    }

    private static func feet(_ runtime: NPCMovementRuntime) -> Float {
        runtime.readouts().first?.feetPosition.x ?? .nan
    }

    @Test func aWalkerStandsAtTheDoorUntilItPasses() throws {
        var runtime = Self.walk()
        var doors: [FormID] = []
        runtime.onDoorCrossing = { doors.append($1) }
        let first = try #require(runtime.loadDoorApproaches().first)
        #expect(first.door == Self.door)
        #expect(first.distance == 40)
        #expect(first.separation == 40)
        #expect(!first.isAtDoor)
        let world = NPCMovementRuntimeTests.world()
        for _ in 0 ..< 100 {
            runtime.advance(by: 0.05, world: world)
        }
        #expect(runtime.loadDoorApproaches().first?.isAtDoor == true)
        #expect(Self.feet(runtime) < 60)
        #expect(doors.isEmpty)
        #expect(runtime.readouts().first?.state == .moving, "the wait is no stuck walk")

        let wrong = runtime.passLoadDoor(Self.actor, door: FormID(0xB00), room: nil) { _, _ in nil }
        #expect(!wrong)
        let passed = runtime.passLoadDoor(Self.actor, door: Self.door, room: nil) { _, _ in nil }
        #expect(passed)
        #expect(Self.feet(runtime) == 1000)
        #expect(doors == [Self.door])
        #expect(runtime.loadDoorApproaches().isEmpty)
        for _ in 0 ..< 200 {
            runtime.advance(by: 0.05, world: world)
        }
        #expect(runtime.readouts().first?.state == .arrived)
    }

    /// A walk may start on the marker in front of its door. The door still counts as used.
    @Test func aWalkThatStartsAtItsDoorReportsTheDoor() {
        var runtime = NPCMovementRuntime()
        var doors: [FormID] = []
        runtime.onDoorCrossing = { doors.append($1) }
        let started = runtime.start(NPCMovementRuntimeTests.start(
            actor: Self.actor, path: NPCMovementRuntimeTests.path(
                waypoints: [.zero, SIMD3(1000, 0, 0), SIMD3(1100, 0, 0)],
                target: SIMD3(1100, 0, 0),
                door: NavigationDoorCrossing(door: Self.door, waypointIndex: 0)
            )
        ))
        #expect(started)
        #expect(Self.feet(runtime) == 0)
        let world = NPCMovementRuntimeTests.world()
        for _ in 0 ..< 200 {
            runtime.advance(by: 0.05, world: world)
        }
        #expect(doors == [Self.door])
        #expect(runtime.readouts().first?.state == .arrived)
    }

    /// An automatic door fades its walker on the way, so the walker can pass before the door.
    /// A leader lands along its path, or along the marker's heading when the path is short.
    @Test(arguments: [(Float(1200), SIMD3<Float>(1100, 0, 0)), (1050, SIMD3(1000, 100, 0))])
    func aLeaderLandsAheadOnItsPath(end: Float, expected: SIMD3<Float>) {
        let radii: [Float] = [20, 20]
        var runtime = Self.walk(end: end)
        runtime.passLoadDoor(
            Self.actor, door: Self.door,
            room: NPCLeaderRoom(radius: 20, followers: radii, heading: 0)
        ) { NPCClearLine(end: $1, isClear: true) }
        let feet = runtime.readouts().first?.feetPosition ?? .zero
        #expect(simd_distance(feet, expected) < 0.01)
    }
}
