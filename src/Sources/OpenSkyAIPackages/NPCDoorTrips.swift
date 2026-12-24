// How a loaded actor uses a load door of its route: the activate action, the use of the door,
// and the fade before it moves. See docs/skyrim/ai/npc-door-travel.md#at-the-door.

public import OpenSkyFormatsESM
import simd

/// The next load door on a walker's path.
nonisolated public struct NPCLoadDoorApproach: Equatable, Sendable {
    public let actor: ReferenceKey
    public let door: FormID
    /// The flat length of the path to the door, and the straight distance to it.
    public let distance: Float
    public let separation: Float
    /// The walker stands at the door and waits.
    public let isAtDoor: Bool
}

/// What a door trip asks of the session.
public struct NPCDoorTripHooks {
    public var isAutomatic: (FormID) -> Bool
    /// Plays the activate action and returns its seconds; nil when nothing plays.
    public var act: (ReferenceKey, FormID) -> Float?
    /// The door's sound, its animation, and its activation by the actor.
    public var use: (ReferenceKey, FormID) -> Void
    /// Fades the actor's body out, then runs the end, then fades it in. False without a body.
    public var fadeOut: (ReferenceKey, @escaping () -> Void) -> Bool
    public var fadeBackIn: (ReferenceKey) -> Void
    /// The room a leader leaves for its followers behind the door; nil without followers.
    public var leaderRoom: (ReferenceKey, FormID) -> NPCLeaderRoom?

    public init(
        isAutomatic: @escaping (FormID) -> Bool,
        act: @escaping (ReferenceKey, FormID) -> Float?,
        use: @escaping (ReferenceKey, FormID) -> Void,
        fadeOut: @escaping (ReferenceKey, @escaping () -> Void) -> Bool,
        fadeBackIn: @escaping (ReferenceKey) -> Void,
        leaderRoom: @escaping (ReferenceKey, FormID) -> NPCLeaderRoom?
    ) {
        self.isAutomatic = isAutomatic
        self.act = act
        self.use = use
        self.fadeOut = fadeOut
        self.fadeBackIn = fadeBackIn
        self.leaderRoom = leaderRoom
    }
}

/// One update of the trips.
public struct NPCDoorTripFrame {
    var hooks: NPCDoorTripHooks
    var isOpening: (FormID) -> Bool
    /// Runs when the fade of an actor ends.
    var onFaded: (ReferenceKey) -> Void

    public init(
        hooks: NPCDoorTripHooks, isOpening: @escaping (FormID) -> Bool,
        onFaded: @escaping (ReferenceKey) -> Void
    ) {
        self.hooks = hooks
        self.isOpening = isOpening
        self.onFaded = onFaded
    }
}

/// The trips of all loaded actors through load doors. A class, because a hook can read the
/// owner of the trips while `advance` runs.
public final class NPCDoorTrips {
    /// The fade of an automatic door starts this far before it.
    nonisolated static let automaticFadeDistance: Float = 150
    /// An actor this near to a door that just opened uses it at once.
    nonisolated static let sharedUseDistance: Float = 250

    nonisolated enum Step: Equatable, Sendable {
        /// The activate action plays for this many seconds more.
        case acting(secondsLeft: Float)
        case fading
        case faded
    }

    nonisolated struct Trip: Equatable, Sendable {
        let door: FormID
        var step: Step
    }

    private(set) var trips: [ReferenceKey: Trip] = [:]
    /// The doors an actor used, until their opening ends.
    private var opening: Set<FormID> = []

    public init() {}

    /// The `ActivationDone` event of the activate action: the door is used at the next update.
    public func activationDone(_ actor: ReferenceKey) {
        guard case .acting = trips[actor]?.step else { return }
        trips[actor]?.step = .acting(secondsLeft: 0)
    }

    /// The body is gone, so the actor moves at the next update.
    public func faded(_ actor: ReferenceKey) {
        guard trips[actor]?.step == .fading else { return }
        trips[actor]?.step = .faded
    }

    /// Returns the actors that move now.
    public func advance(
        _ approaches: [NPCLoadDoorApproach], by seconds: Float, frame: NPCDoorTripFrame
    ) -> [(actor: ReferenceKey, door: FormID)] {
        dropLeft(approaches, hooks: frame.hooks)
        let opened = opening.filter { !frame.isOpening($0) }
        opening.subtract(opened)
        var moving: [(actor: ReferenceKey, door: FormID)] = []
        for approach in approaches {
            let actor = approach.actor
            switch trips[actor]?.step {
            case .faded:
                trips[actor] = nil
                moving.append((actor, approach.door))
            case .fading:
                break
            case let .acting(left):
                // The clip ends in one update, and the door is used in the next.
                if left <= 0 {
                    use(approach, frame: frame)
                } else {
                    trips[actor]?.step = .acting(secondsLeft: left - max(seconds, 0))
                }
            case nil:
                begin(approach, justOpened: opened, frame: frame)
            }
        }
        return moving
    }

    private func begin(
        _ approach: NPCLoadDoorApproach, justOpened: Set<FormID>, frame: NPCDoorTripFrame
    ) {
        let (actor, door) = (approach.actor, approach.door)
        if frame.hooks.isAutomatic(door) {
            if approach.distance <= Self.automaticFadeDistance {
                fade(actor, at: door, frame: frame)
            }
        } else if justOpened.contains(door), approach.separation <= Self.sharedUseDistance {
            use(approach, frame: frame)
        } else if approach.isAtDoor {
            if let seconds = frame.hooks.act(actor, door), seconds > 0 {
                trips[actor] = Trip(door: door, step: .acting(secondsLeft: seconds))
            } else {
                use(approach, frame: frame)
            }
        }
    }

    private func use(_ approach: NPCLoadDoorApproach, frame: NPCDoorTripFrame) {
        frame.hooks.use(approach.actor, approach.door)
        // The use of a door that stands open closes it, and nothing opens.
        if frame.isOpening(approach.door) {
            opening.insert(approach.door)
        }
        fade(approach.actor, at: approach.door, frame: frame)
    }

    private func fade(
        _ actor: ReferenceKey, at door: FormID, frame: NPCDoorTripFrame
    ) {
        let fades = frame.hooks.fadeOut(actor) { frame.onFaded(actor) }
        trips[actor] = Trip(door: door, step: fades ? .fading : .faded)
    }

    /// An actor that got another path, stopped, or left the loaded world makes no move.
    private func dropLeft(_ approaches: [NPCLoadDoorApproach], hooks: NPCDoorTripHooks) {
        let doors = Dictionary(uniqueKeysWithValues: approaches.map { ($0.actor, $0.door) })
        for (actor, trip) in trips.sorted(by: { $0.key < $1.key }) where doors[actor] != trip.door {
            trips[actor] = nil
            hooks.fadeBackIn(actor)
        }
    }
}

/// Where an actor that leads followers lands behind a door
/// (docs/skyrim/ai/npc-door-travel.md#the-landing-place-of-a-leader).
nonisolated public struct NPCLeaderRoom: Equatable, Sendable {
    static let spacing: Float = 10

    /// How far ahead of the arrival point the leader lands when the way is clear.
    public let distance: Float
    let radius: Float
    /// The arrival marker's heading in radians.
    let heading: Float

    /// Nil without followers, or when the sum is not above 0.
    public init?(radius: Float, followers: [Float], heading: Float) {
        guard let first = followers.first else { return nil }
        let room = followers.reduce(Float(0)) { $0 + 2 * $1 + Self.spacing }
        distance = room - first + radius
        guard distance > 0 else { return nil }
        self.radius = radius
        self.heading = heading
    }

    /// The landing place without a path that is long enough. `clearTo` walks the navmesh in a
    /// straight line and returns where it stops, or nil off the navmesh.
    func point(
        from arrival: SIMD3<Float>,
        clearTo: (_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> NPCClearLine?
    ) -> SIMD3<Float> {
        let ahead = SIMD3(sin(heading), cos(heading), 0)
        guard let first = clearTo(arrival, arrival + ahead * distance) else { return arrival }
        var stop = first
        if first.isClear {
            guard let second = clearTo(first.end, first.end + ahead * radius) else {
                return first.end
            }
            if second.isClear {
                return first.end
            }
            stop = second
        }
        let length = simd_distance(arrival, stop.end)
        guard length > radius else { return arrival }
        return arrival + (stop.end - arrival) * ((length - radius) / length)
    }
}

/// A straight walk over the navmesh, up to its goal or the first edge that blocks it.
nonisolated public struct NPCClearLine: Equatable, Sendable {
    public let end: SIMD3<Float>
    public let isClear: Bool

    public init(end: SIMD3<Float>, isClear: Bool) {
        self.end = end
        self.isClear = isClear
    }
}
