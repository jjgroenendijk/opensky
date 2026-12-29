// What a fighter that runs from its foes, or hides from them, does now.
// See docs/skyrim/combat/fleeing.md#the-flight-in-a-fight.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated struct CombatEscape: Equatable, Sendable {
    enum Goal: Equatable, Sendable {
        /// Where an ally stood, and how near is near enough.
        case ally(SIMD3<Float>, within: Float)
        case door(CombatSearchDoor)
        case farPlace
    }

    enum Task: Equatable, Sendable {
        /// Takes the first step that works at the next update.
        case choose
        case run(Goal)
        /// The actor stands at the door and goes through it.
        case pass(ReferenceKey)
        case hide(CombatHiding)
    }

    static let lineSeconds: ClosedRange<Float> = 3 ... 5
    static let doorChance: Float = 0.33
    static let doorDistance: Float = 1024
    /// No target of the group stands this near to the door.
    static let doorFoeDistance: Float = 128
    static let sameDoorSeconds: Double = 30
    static let allyDistances: ClosedRange<Float> = 1536 ... 4096
    /// Added to both body radii.
    static let allyReach: Float = 64

    /// A fighter that does not flee hides too, when nothing it has reaches its target.
    let flees: Bool
    var task = Task.choose
    /// Seconds until the next flee line.
    var untilLine: Float = 0
    /// It went through a door into a place that is not loaded.
    var isAway = false

    var taskName: String {
        switch task {
        case .choose: "choose"
        case .run(.ally): "runToAlly"
        case .run(.door): "runToDoor"
        case .run(.farPlace): "runToFarPlace"
        case .pass: "passDoor"
        case .hide: "hide"
        }
    }

    /// One step of the time between two lines. True when a line is due.
    mutating func linesUp(by seconds: Float, unit: () -> Float) -> Bool {
        untilLine -= seconds
        guard untilLine <= 0 else { return false }
        let span = Self.lineSeconds.upperBound - Self.lineSeconds.lowerBound
        untilLine = Self.lineSeconds.lowerBound + unit() * span
        return true
    }
}

/// The last door an actor fled through, on the step clock.
nonisolated struct CombatFledDoor: Equatable, Sendable {
    let door: ReferenceKey
    let time: Double

    func bars(_ other: ReferenceKey, now: Double) -> Bool {
        other == door && now - time < CombatEscape.sameDoorSeconds
    }
}

/// How far a run goes, and round whom it goes.
nonisolated struct CombatFarPlace: Equatable, Sendable {
    /// The run is tried only while the target is this near.
    static let targetDistance = (outdoors: Float(8192), indoors: Float(4096))
    /// The goal is this much farther from the target than the actor is now.
    static let addedDistance = (outdoors: Float(4096), indoors: Float(2048))
    /// Foes this near get a zone, of this radius plus the foe's own.
    static let foeDistance: Float = 3072
    static let foeRadius: Float = 256

    /// Nil while the target is too far away.
    static func estimate(
        from actor: SIMD3<Float>, target: SIMD3<Float>, isIndoors: Bool
    ) -> NavigationSpotEstimate? {
        let distance = simd_distance(actor, target)
        let limit = isIndoors ? targetDistance.indoors : targetDistance.outdoors
        guard distance <= limit else { return nil }
        let added = isIndoors ? addedDistance.indoors : addedDistance.outdoors
        return .away(from: target, distance: distance + added)
    }

    static func zone(
        round foe: SIMD3<Float>, radius: Float, isClosed: Bool
    ) -> CombatWalk.Zone {
        isClosed ? .closed(round: foe, radius: foeRadius + radius)
            : .init(centre: foe, radius: foeRadius + radius, cost: 1)
    }
}

/// An actor that hides, with the tests that end it
/// (docs/skyrim/combat/fleeing.md#the-hiding).
nonisolated struct CombatHiding: Equatable, Sendable {
    static let testSeconds = (first: Float(1), later: Float(0.5))
    /// How far ahead the places of both are taken for a target in sight.
    static let lookAheadSeconds: Float = 0.5
    /// These have the sizes of both bodies added.
    static let endDistance = (unseen: Float(128), seen: Float(384))

    struct Facts: Equatable, Sendable {
        /// When it was last attacked, on the step clock.
        var attackedAt: Double?
        var seesTarget = false
        var distance: Float = .infinity
        /// The distance between the places both will have.
        var distanceSoon: Float = .infinity
        var sizes: Float = 0
    }

    let startedAt: Double
    /// Where it faced at the start.
    let yaw: Float
    var untilTest: Float = testSeconds.first

    /// One step. True when a test is due.
    mutating func advance(by seconds: Float) -> Bool {
        untilTest -= seconds
        guard untilTest <= 0 else { return false }
        untilTest = Self.testSeconds.later
        return true
    }

    func ends(_ facts: Facts) -> Bool {
        if let attackedAt = facts.attackedAt, attackedAt > startedAt {
            return true
        }
        return facts.seesTarget ? facts.distanceSoon < Self.endDistance.seen + facts.sizes
            : facts.distance < Self.endDistance.unseen + facts.sizes
    }
}

/// Whether a fighter that does not flee hides
/// (docs/skyrim/combat/fleeing.md#hiding-without-a-flight).
nonisolated struct CombatHidingNeed: Equatable, Sendable {
    static let attackedSeconds: Double = 1
    static let shotRange: Float = 1024
    static let shotAngle: Float = 30 * .pi / 180
    /// The limit straight ahead of the target and at `shotAngle`.
    static let shotDistance = (ahead: Float(4096), aside: Float(1024))

    var isHiding = false
    /// Nil when nobody attacked it yet.
    var secondsSinceAttack: Double?
    /// The greatest range of the target's own equipment.
    var targetRange: Float = 0
    /// The flat angle between where the target faces and the fighter.
    var targetAngle: Float = .pi
    var distance: Float = .infinity
    var sizes: Float = 0

    var mustHide: Bool {
        isHiding || secondsSinceAttack.map { $0 < Self.attackedSeconds } == true || targetShoots
    }

    private var targetShoots: Bool {
        guard targetRange + sizes > Self.shotRange, targetAngle <= Self.shotAngle else {
            return false
        }
        let share = targetAngle / Self.shotAngle
        let limit = Self.shotDistance.ahead
            + share * (Self.shotDistance.aside - Self.shotDistance.ahead)
        return distance < limit + sizes
    }
}
