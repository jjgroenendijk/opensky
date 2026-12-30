// What a combat group knows of one target, as the fight reads it.
// See docs/skyrim/ai/detection.md#keeping-a-combat-target.

public import OpenSkyFormatsESM
import simd

/// The group a record belongs to, and its target. Observers outside a group share the
/// records without one.
nonisolated public struct CombatRecordKey: Hashable, Sendable {
    public var group: Int?
    public var target: ReferenceKey

    public init(group: Int?, target: ReferenceKey) {
        self.group = group
        self.target = target
    }
}

/// One combat group as detection needs it.
nonisolated public struct PerceptionGroup: Equatable, Sendable {
    public var id: Int
    public var members: [ReferenceKey]
    public var targets: [ReferenceKey]

    public init(id: Int, members: [ReferenceKey], targets: [ReferenceKey]) {
        self.id = id
        self.members = members
        self.targets = targets
    }
}

/// A group member that is not loaded, or far away, with one target of its group.
nonisolated public struct PerceptionDistantPair: Equatable, Sendable {
    public var pair: DetectionPairKey
    /// The straight distance between their stored positions.
    public var distance: Float
    public var targetFeet: SIMD3<Float>
    /// The target is at the High process level.
    public var isTargetHigh: Bool

    public init(
        pair: DetectionPairKey, distance: Float, targetFeet: SIMD3<Float>, isTargetHigh: Bool
    ) {
        self.pair = pair
        self.distance = distance
        self.targetFeet = targetFeet
        self.isTargetHigh = isTargetHigh
    }
}

nonisolated public struct CombatTargetRecord: Equatable, Sendable {
    public static let maximumPoints: Float = 100
    /// A new record's points: one below the maximum.
    public static let firstPoints: Float = maximumPoints - 1

    public var phase = CombatTargetTrack.Phase.hidden
    /// The best detection value of any member now, or nil when no member has checked.
    public var value: Float?
    public var points = firstPoints
    /// How long the target is lost, 0 while it is not.
    public var lostSeconds: Float = 0
    public var lastKnown: SIMD3<Float>?
    /// The age of `lastKnown`.
    public var lastKnownAge: Float = .infinity
    /// A member once had it in view.
    public var wasSeen = false
    /// The last detection event a member heard of the target.
    public var heard: CombatHeardPlace?

    public init() {}

    public static func noticed(at position: SIMD3<Float>, value: Float = 100) -> Self {
        var record = Self()
        record.phase = .noticed
        record.value = value
        record.points = 0
        record.lastKnown = position
        record.lastKnownAge = 0
        return record
    }

    /// Detected for the choice of a target. The current target also counts while noticed.
    public func isDetected(isCurrent: Bool) -> Bool {
        guard phase != .lost else { return false }
        return (value ?? -1) > 0 && points <= 0 || isCurrent && phase == .noticed
    }
}

/// Where a member heard a detection event, and how long ago.
nonisolated public struct CombatHeardPlace: Equatable, Sendable {
    public var position: SIMD3<Float>
    public var age: Float

    public init(position: SIMD3<Float>, age: Float = 0) {
        self.position = position
        self.age = age
    }
}
