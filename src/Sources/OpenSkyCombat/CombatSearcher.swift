// What one member of a searching group does now.
// See docs/skyrim/combat/search.md#what-each-member-does.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

/// A look behind a load door: the walk to it, the turn, and the time out of sight.
nonisolated struct CombatSearchDoorLook: Equatable, Sendable {
    /// The member comes back this long after its fade began.
    static let goneSeconds: Float = 3

    let door: CombatSearchDoor
    var isAtDoor = false
    /// Nil until the fade began.
    var goneSeconds: Float?
}

nonisolated struct CombatSearcher: Equatable, Sendable {
    enum Task: Equatable, Sendable {
        case stand(seconds: Float)
        /// Turns to a point it checks from where it stands.
        case turn(toPoint: SIMD3<Float>)
        case walk(toPoint: SIMD3<Float>, untilTest: Float)
        case look(at: NavigationSearchTile, untilTest: Float)
        /// The wander, or the way to the centre.
        case stroll(to: SIMD3<Float>)
        case door(CombatSearchDoorLook)
    }

    static let firstWaitSeconds: Float = 1
    static let idleSeconds: Float = 0.25
    static let newPointSeconds: Float = 0.25
    /// It looks round for longer after a point with more than `freshSeconds` left.
    static let lookSeconds = (fresh: Float(2.5), usual: Float(1))
    static let freshSeconds: Float = 30
    /// The first and the later tests of a point during the walk to it.
    static let testSeconds = (first: Float(2), later: Float(1))
    static let checkDistance: Float = 512
    static let turnTolerance: Float = 5 * .pi / 180

    var task = Task.stand(seconds: firstWaitSeconds)
    /// The step before the task worked, so a door or a look round comes next.
    var looksRound = false
    /// The time left of the last point it set out for, at that moment.
    var pointSeconds: Float?
    var untilNewPoint = newPointSeconds
    var newestPoint: Int

    /// Where its present path goes.
    var goal: SIMD3<Float>? {
        switch task {
        case .stand, .turn: nil
        case let .walk(point, _): point
        case let .look(tile, _): tile.centre
        case let .stroll(goal): goal
        case let .door(look): look.isAtDoor ? nil : look.door.standing
        }
    }

    var taskName: String {
        switch task {
        case .stand: "stand"
        case .turn: "turnToPoint"
        case .walk: "walkToPoint"
        case .look: "walkToUnseenPart"
        case .stroll: "stroll"
        case .door: "door"
        }
    }

    var door: CombatSearchDoorLook? {
        guard case let .door(look) = task else { return nil }
        return look
    }

    var lookRoundSeconds: Float {
        (pointSeconds ?? 0) > Self.freshSeconds ? Self.lookSeconds.fresh : Self.lookSeconds.usual
    }

    /// Whether a point made since the last test breaks off the task.
    mutating func hearsOfNewPoint(_ points: CombatSearchPoints, seconds: Float) -> Bool {
        untilNewPoint -= seconds
        guard untilNewPoint <= 0 else { return false }
        untilNewPoint = Self.newPointSeconds
        let known = newestPoint
        newestPoint = points.newestID
        return points.points.contains { $0.id > known && $0.secondsLeft >= pointSeconds ?? 0 }
    }

    /// How near is near enough to a triangle that some member has seen by now.
    static func seenDistance(openEdges: Int) -> Float {
        switch openEdges {
        case 1: 256
        case 2: 384
        default: 512
        }
    }

    static func pace(forPoint secondsLeft: Float) -> CombatPace {
        secondsLeft > urgentSeconds ? .run : .jog
    }

    private static let urgentSeconds: Float = 45
}

/// What a whole group shares of its search.
nonisolated struct CombatGroupSearch: Equatable, Sendable {
    /// Clues older than these when the search starts no longer count.
    static let hitAge: Float = 10
    static let knownAge: Float = 30
    static let heardAge: Float = 5
    /// A new detection event comes this long after the last one, this far from it.
    static let heardGap: Float = 1
    static let heardDistance: Float = 64
    /// Nobody tries a door again after this many paths that failed.
    static let doorFailures = 4

    /// The last one worked out. The map follows only a larger change.
    var area: NavigationSearchArea?
    var map: CombatSearchMap?
    var untilArea = CombatSearchArea.updateSeconds
    var untilMark: Float = 0
    /// The doors that a member went to.
    var takenDoors: Set<ReferenceKey> = []
    var failedDoors: [ReferenceKey: Int] = [:]
    var lastHeard: CombatSearchHeard?

    func mayTry(_ door: ReferenceKey) -> Bool {
        !takenDoors.contains(door) && failedDoors[door, default: 0] < Self.doorFailures
    }

    /// Whether an event at `place` is a new one.
    func isNew(_ place: SIMD3<Float>, at now: Double) -> Bool {
        guard let lastHeard else { return true }
        return now - lastHeard.time > Double(Self.heardGap)
            && simd_distance(place, lastHeard.place) > Self.heardDistance
    }
}

nonisolated struct CombatSearchHeard: Equatable, Sendable {
    var place: SIMD3<Float>
    var time: Double
}

/// Where a listed target stood when it struck a member, on the step clock.
nonisolated struct CombatGroupHit: Equatable, Sendable {
    var place: SIMD3<Float>
    var time: Double
}
