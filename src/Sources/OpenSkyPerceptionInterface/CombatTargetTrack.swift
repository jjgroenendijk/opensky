// What a combat group remembers of one target: noticed, lost, and where it was last
// known. See docs/skyrim/ai/detection.md#keeping-a-combat-target.

import simd

/// The facts of one step that decide whether a target is kept or lost.
nonisolated public struct CombatTargetSighting: Equatable, Sendable {
    /// The highest detection value of any member. Nil before the first check.
    public var value: Float?
    /// The value is above 0 and either the stealth points are 0 or it passed the threshold.
    public var counts: Bool
    /// The target's true position.
    public var position: SIMD3<Float>
    public var isInvisible = false
    /// A member has the target in its view cone with a line of sight.
    public var memberSeesTarget = false

    public init(value: Float?, counts: Bool, position: SIMD3<Float>) {
        self.value = value
        self.counts = counts
        self.position = position
    }
}

nonisolated public struct CombatTargetTrack: Equatable, Sendable {
    public enum Phase: String, Sendable {
        case hidden, noticed, lost
    }

    /// The last known position follows the target this long after a sighting.
    public static let followSeconds: Float = 10
    /// It follows only while the target stays this near where it was seen.
    public static let followRadius: Float = 768
    /// The target is lost this long after the last known position stopped following.
    public static let lostAfterSeconds: Float = 10
    /// Observers outside a group forget a lost target after this long.
    public static let forgetSeconds: Float = 30
    /// A hit by the target and a detection event cap the stealth points at these.
    public static let hitPointCap: Float = 50
    public static let eventPointCap: Float = 75

    public private(set) var phase = Phase.hidden
    /// The group has the target on its list: a member perceived it, or it hit a member.
    public private(set) var isListed = false
    public private(set) var seenAt: SIMD3<Float>?
    /// A sighting that counted came with a clear view.
    public private(set) var wasSeen = false
    public private(set) var lastKnown: SIMD3<Float>?
    /// The last place where a member was hit by the target or heard an event of it.
    public private(set) var heard: CombatHeardPlace?
    private var sinceSighting: Float = 0
    /// The age of the last known position.
    public private(set) var lastKnownAge: Float = .infinity
    public private(set) var lostSeconds: Float = 0

    public init() {}

    /// The record of a target on a group's list.
    public static func listed() -> Self {
        var track = Self()
        track.isListed = true
        return track
    }

    public mutating func advance(_ sighting: CombatTargetSighting, by seconds: Float) {
        guard seconds.isFinite, seconds > 0 else { return }
        heard?.age += seconds
        if sighting.counts {
            wasSeen = wasSeen || sighting.memberSeesTarget
            notice(at: sighting.position)
            return
        }
        lastKnownAge += seconds
        if phase == .noticed {
            follow(sighting, by: seconds)
        }
        if phase != .lost, isLost(sighting) {
            lose()
        }
        if phase == .lost {
            lostSeconds += seconds
        }
    }

    /// The group notices the target at `position`, as a sighting that counts does.
    public mutating func notice(at position: SIMD3<Float>) {
        phase = .noticed
        isListed = true
        seenAt = position
        lastKnown = position
        sinceSighting = 0
        lastKnownAge = 0
        lostSeconds = 0
    }

    /// A member reports the target in clear view at `position`.
    public mutating func see(at position: SIMD3<Float>) {
        wasSeen = true
        notice(at: position)
    }

    /// A place to search, from a hit or a detection event. It changes no last known position.
    public mutating func addSearchPlace(_ position: SIMD3<Float>) {
        isListed = true
        heard = CombatHeardPlace(position: position)
    }

    /// Takes in the record another group kept of the same target: the later place stays, and
    /// the other group's state replaces this one
    /// (docs/skyrim/combat/groups.md#joining-and-merging).
    public mutating func merge(_ incoming: Self) {
        phase = incoming.phase
        lostSeconds = incoming.lostSeconds
        isListed = isListed || incoming.isListed
        wasSeen = wasSeen || incoming.wasSeen
        if incoming.lastKnownAge < lastKnownAge {
            lastKnown = incoming.lastKnown
            lastKnownAge = incoming.lastKnownAge
            seenAt = incoming.seenAt
            sinceSighting = incoming.sinceSighting
        }
        if let place = incoming.heard, place.age < heard?.age ?? .infinity {
            heard = place
        }
    }

    private mutating func follow(_ sighting: CombatTargetSighting, by seconds: Float) {
        sinceSighting += seconds
        let isNear = seenAt.map {
            simd_distance($0, sighting.position) <= Self.followRadius
        } ?? false
        if sinceSighting < Self.followSeconds, isNear {
            lastKnown = sighting.position
            lastKnownAge = 0
        } else if lastKnownAge >= Self.lostAfterSeconds {
            lose()
        }
    }

    /// The rules that need no timer.
    private func isLost(_ sighting: CombatTargetSighting) -> Bool {
        guard let value = sighting.value else { return false }
        if value > 0 {
            return true
        }
        guard phase == .noticed else { return isListed }
        return value < 0 && sighting.memberSeesTarget && sighting.isInvisible
    }

    private mutating func lose() {
        phase = .lost
        isListed = true
        lostSeconds = 0
    }
}
