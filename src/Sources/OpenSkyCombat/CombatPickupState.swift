// How far a fighter is with a weapon it picks up
// (docs/skyrim/combat/weapon-pickup.md#the-walk-and-the-pick-up).

import OpenSkyFormatsESM

/// One thing a fighter goes to and takes.
nonisolated struct CombatPickupRun: Equatable, Sendable {
    enum Stage: Equatable, Sendable {
        case start
        case walk
        /// The end of a swing or a shout, and the turn to the thing.
        case arrival
        /// The weapon in hand goes away.
        case putAway
        case pause(Float)
        /// The seconds until the thing is taken, nil once it is, and until the clip ends.
        case clip(takesIn: Float?, endsIn: Float)

        /// The word of the readout.
        var name: String {
            switch self {
            case .start, .walk: "walk"
            case .arrival: "arrival"
            case .putAway: "putAway"
            case .pause: "pause"
            case .clip: "clip"
            }
        }
    }

    let goal: CombatPickupGoal
    /// The arrows of a bow, which come next.
    var arrows: CombatPickupGoal?
    var isArrows = false
    /// How far the fighter looked when it found the thing.
    var searchDistance: Float = 0
    var stage = Stage.start

    init(_ goal: CombatPickupGoal) {
        self.goal = goal
    }
}

/// The wait and the goal of one fighter.
nonisolated struct CombatPickupState: Equatable, Sendable {
    /// After everything was taken.
    static let restSeconds: Float = 15
    /// After a pick-up that failed, or that did not start.
    static let retrySeconds: Float = 5
    static let disarmedSeconds: Float = 0.5
    static let pauseSeconds: Float = 1
    /// Without a clip, or in one without the event.
    static let takeSeconds: Float = 0.01

    var untilSearch: Float = 0
    var sinceDisarm: Float = .infinity
    var run: CombatPickupRun?

    /// The fighter ends what it does and begins nothing new.
    var isArriving: Bool {
        run?.stage == .arrival
    }

    /// The fighter does nothing but pick up.
    var isAtItem: Bool {
        switch run?.stage {
        case nil, .start, .walk, .arrival: false
        case .putAway, .pause, .clip: true
        }
    }

    mutating func noteDisarm() {
        sinceDisarm = 0
        untilSearch = Self.disarmedSeconds
    }

    mutating func end(succeeded: Bool) {
        run = nil
        untilSearch = succeeded ? Self.restSeconds : Self.retrySeconds
    }
}
