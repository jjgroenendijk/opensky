// A walker finds the doors on its way with a small box ahead of its body, opens a closed one,
// and waits for it. See docs/skyrim/ai/navigation.md#doors-on-the-path.

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

/// What a walker asks the world about a door in its box.
public struct NPCDoorHooks {
    /// The door in the box, never a load door.
    public var doorIn: (OrientedCube) -> FormID?
    public var phase: (FormID) -> NPCDoorPhase
    /// The lock and owner check of a door for an actor, who fights or not.
    public var mayUse: (ReferenceKey, FormID, _ isCombat: Bool) -> Bool

    public init(
        doorIn: @escaping (OrientedCube) -> FormID?,
        phase: @escaping (FormID) -> NPCDoorPhase,
        mayUse: @escaping (ReferenceKey, FormID, _ isCombat: Bool) -> Bool
    ) {
        self.doorIn = doorIn
        self.phase = phase
        self.mayUse = mayUse
    }
}

/// The raw values are the `GetOpenState` codes.
nonisolated public enum NPCDoorPhase: Int32, Equatable, Sendable {
    case open = 1
    case opening
    case closed
    case closing
}

nonisolated enum NPCDoorBox {
    /// At most this many boxes are tested in one frame, for all actors together.
    static let testsPerFrame = 2
    static let widthShare: Float = 0.4
    static let heightShare: Float = 0.25
    /// The least width and length of an actor.
    static let leastSize: Float = 32
    static let defaultHeight: Float = 128
    /// At or below this deceleration the braking distance is 0.
    static let leastDeceleration: Float = 5

    static func brakingDistance(speed: Float, deceleration: Float) -> Float {
        deceleration > leastDeceleration ? speed * speed / (2 * deceleration) : 0
    }

    /// The point `distance` along `points`, or their end, and the way the path goes there.
    static func place(
        along points: [SIMD3<Float>], at distance: Float
    ) -> (point: SIMD3<Float>, direction: SIMD2<Float>)? {
        var left = distance
        var last: (point: SIMD3<Float>, direction: SIMD2<Float>)?
        for (from, to) in zip(points, points.dropFirst()) {
            let length = simd_distance(from, to)
            guard length > 0 else { continue }
            let direction = SIMD2(to.x - from.x, to.y - from.y)
            if left <= length {
                return (from + (to - from) * (left / length), direction)
            }
            left -= length
            last = (to, direction)
        }
        return last
    }
}

extension NPCMover {
    /// True for a walker on a path over the ground that does not wait for a door already.
    var looksForDoors: Bool {
        state == .moving && !followsStaticPath && hop == nil && awaitedDoor == nil
            && !isAtLoadDoor
    }

    /// The box ahead: at the braking distance plus half the actor's length, but not past the
    /// next jump or the end of the path.
    var doorBox: OrientedCube? {
        guard path.waypoints.indices.contains(waypointIndex) else { return nil }
        let jump = path.ledgeCrossings.map(\.waypointIndex).filter { $0 >= waypointIndex }.min()
        let points = [controller.feetPosition]
            + path.waypoints[waypointIndex ... (jump ?? path.waypoints.count - 1)]
        let size = simd_max(
            2 * (halfSize ?? .zero), SIMD2(repeating: NPCDoorBox.leastSize)
        )
        let rate = movementSpeeds.ramp?.decelerationTime ?? 0
        let braking = NPCDoorBox.brakingDistance(
            speed: lastStep?.speed ?? 0,
            deceleration: speed(of: .run) / (rate > 0 ? rate : 1)
        )
        guard let place = NPCDoorBox.place(along: points, at: braking + size.y / 2)
        else { return nil }
        let halfEdge = NPCDoorBox.widthShare * size.x / Float(3).squareRoot()
        let lift = NPCDoorBox.heightShare * boxHeight + halfEdge
        return OrientedCube(
            centre: place.point + SIMD3(0, 0, lift), halfEdge: halfEdge,
            yaw: atan2(place.direction.y, place.direction.x) + .pi / 4
        )
    }

    /// Tests the box ahead. Returns the door the walker must use at its next update.
    mutating func testDoorBox(
        world: NPCMovementWorld, emissions: inout NPCMoverEmissions
    ) -> FormID? {
        guard let doors = world.doors, let door = doorBox.flatMap(doors.doorIn) else { return nil }
        switch doors.phase(door) {
        case .closed where opensDoors && doors.mayUse(actor, door, isCombat):
            awaitedDoor = door
            return door
        case .closed, .opening, .closing:
            if isAtGoal {
                finish(.arrived, reason: .arrival, emissions: &emissions)
            }
        case .open:
            if
                !isAtGoal,
                !replacePath(avoiding: [], world: world, emissions: &emissions)
            {
                fail(.noPath, emissions: &emissions)
            }
        }
        return nil
    }

    /// The step of a walker that waits for a door: one that opens in its way, or a load door
    /// whose trip is not over. Nil when it may go.
    /// It keeps its facing and slows down as its race does.
    mutating func doorWaitStep(
        frameTime: Float, world: NPCMovementWorld
    ) -> NPCMoverStepPlan? {
        if let door = awaitedDoor, world.doors?.phase(door) != .opening {
            awaitedDoor = nil
        }
        guard awaitedDoor != nil || isAtLoadDoor else { return nil }
        guard let ramp = currentRamp else {
            raceRamp.speed = 0
            return NPCMoverStepPlan(speed: 0, gait: gait, yaw: yaw)
        }
        let step = rampedStep(target: (0, yaw), ramp: ramp, gait: gait, frameTime: frameTime)
        return NPCMoverStepPlan(speed: step.speed, gait: gait, yaw: yaw)
    }
}

/// Whose box is tested next: the walkers take turns.
struct NPCDoorTurns {
    private var waiting: [ReferenceKey] = []
    /// Those who had their turn since the last call of `next`. They go behind the others.
    private var served: Set<ReferenceKey> = []

    /// The walkers whose box may be tested this frame, from all that look for doors.
    mutating func next(of lookers: [ReferenceKey]) -> Set<ReferenceKey> {
        let looking = Set(lookers)
        let known = Set(waiting)
        let present = waiting.filter { looking.contains($0) }
        waiting = present.filter { !served.contains($0) }
            + lookers.filter { !known.contains($0) }
            + present.filter { served.contains($0) }
        served = []
        return Set(waiting.prefix(NPCDoorBox.testsPerFrame))
    }

    /// `actor` had its turn.
    mutating func took(_ actor: ReferenceKey) {
        served.insert(actor)
    }
}

extension NPCMovementRuntime {
    /// The walkers whose door box is tested in this frame.
    mutating func takeDoorTurns(world: NPCMovementWorld) -> Set<ReferenceKey> {
        guard world.doors != nil else { return [] }
        return doorTurns.next(of: movers.filter(\.value.looksForDoors).keys.sorted())
    }

    mutating func noteDoorTest(
        _ test: (wasMade: Bool, order: FormID?), by actor: ReferenceKey
    ) {
        guard test.wasMade else { return }
        doorTurns.took(actor)
        if let door = test.order {
            doorOrders.append((actor, door))
        }
    }

    /// The doors walkers ordered to use since the last call, each before its actor's next update.
    public mutating func takeDoorOrders() -> [(actor: ReferenceKey, door: FormID)] {
        defer { doorOrders = [] }
        return doorOrders
    }
}
