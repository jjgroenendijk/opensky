// The aggro radius of the AI Data tab: an actor warns a stranger that comes near, and
// attacks one that comes nearer or stays. docs/skyrim/ai/aggro-radius.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
import simd

/// The three distances of one actor, in game units. Zero switches a distance off.
nonisolated public struct AggroRadius: Equatable, Sendable {
    public var warn: Float
    public var warnOrAttack: Float
    public var attack: Float
    /// Whether a new warning may start. One that runs goes on without it.
    public var isOn: Bool

    public init(warn: Float, warnOrAttack: Float, attack: Float, isOn: Bool = true) {
        self.warn = warn
        self.warnOrAttack = warnOrAttack
        self.attack = attack
        self.isOn = isOn
    }
}

nonisolated public enum AggroZone: String, Equatable, Sendable {
    case outside
    case warn
    case warnOrAttack
    case attack
}

/// How far one actor's warning of its target has come.
nonisolated public struct AggroWatch: Equatable, Sendable {
    public var zone = AggroZone.outside
    /// Seconds since the watch began or the last warning.
    public var timer: Float = 0
    /// Warnings given inside the warn-or-attack distance.
    public var warnings = 0
    /// Whom the actor warns: the player or one of the player's teammates.
    public var target: ReferenceKey?
    /// Seconds since the actor last detected the target.
    public var undetected: Float = 0

    public init() {}
}

/// What an actor knows of the target it may warn.
nonisolated public enum AggroAwareness: Equatable, Sendable {
    case unaware
    case noticed
    case detected
}

/// What one step of a watch asks of the actor.
nonisolated public enum AggroStepOutcome: Equatable, Sendable {
    case waits
    /// An interval ended with the target in sight: the actor says its warning line.
    case warns
    case attacks
}

nonisolated public enum AggroRadiusRule {
    /// A warning needs the actor to face its target within this angle.
    public static let lineFacingRadians: Float = 20 * .pi / 180
    /// The weapon events of the warning, as a guard's warning raises them.
    public static let drawEvent = "WeapEquip"
    public static let sheatheEvent = "Unequip"

    /// The vanilla `fWarningTimer`: seconds between two warnings.
    public static let warnInterval: Float = 5
    /// The actor attacks at the first interval that ends with more warnings than this.
    public static let maximumWarnings = 2

    /// A warning ends once the actor has not detected its target for longer than this.
    public static let forgetSeconds: Float = 5

    /// The Aggression of a Frenzied actor.
    public static let frenzied: Float = 3

    /// Whether an actor may warn and attack a target it regards with `reaction`: a stranger
    /// or an enemy, or any target when either of the two is Frenzied.
    public static func qualifies(
        reaction: ActorReaction, aggression: Float, targetAggression: Float
    ) -> Bool {
        reaction >= .neutral || max(aggression, targetAggression) >= frenzied
    }

    /// The innermost zone that holds `distance`.
    public static func zone(distance: Float, radius: AggroRadius) -> AggroZone {
        guard distance.isFinite else { return .outside }
        if distance < radius.attack {
            return .attack
        }
        if distance < radius.warnOrAttack {
            return .warnOrAttack
        }
        return distance < radius.warn ? .warn : .outside
    }

    /// Whether the actor still knows its target after a step of `seconds`. A warning starts
    /// when the actor notices the target.
    public static func knows(
        _ watch: AggroWatch, awareness: AggroAwareness, after seconds: Float
    ) -> Bool {
        guard watch.zone != .outside else { return awareness != .unaware }
        return awareness == .detected || watch.undetected + max(0, seconds) <= forgetSeconds
    }

    /// One step of the watch. The actor attacks at once inside the attack distance. Each
    /// interval ends in a warning, which counts only inside the warn-or-attack distance. An
    /// actor that does not face and detect the target then tries again at the next step.
    public static func advance(
        _ watch: AggroWatch, zone: AggroZone, by seconds: Float,
        interval: Float = warnInterval, awareness: AggroAwareness = .detected,
        faces: Bool = true
    ) -> (watch: AggroWatch, outcome: AggroStepOutcome) {
        guard zone != .outside, knows(watch, awareness: awareness, after: seconds)
        else { return (AggroWatch(), .waits) }
        var next = watch
        next.undetected = awareness == .detected ? 0 : watch.undetected + max(0, seconds)
        next.zone = zone
        guard zone != .attack else { return (next, .attacks) }
        next.timer += max(0, seconds)
        guard next.timer >= interval else { return (next, .waits) }
        if zone == .warnOrAttack, next.warnings > maximumWarnings {
            return (next, .attacks)
        }
        guard faces, awareness == .detected else { return (next, .waits) }
        next.timer = 0
        if zone == .warnOrAttack {
            next.warnings += 1
        }
        return (next, .warns)
    }

    /// True when an actor at `feet` with `yaw`, counter-clockwise from +X, faces `target`
    /// closely enough to warn it.
    public static func faces(
        _ target: SIMD3<Float>, from feet: SIMD3<Float>, yaw: Float
    ) -> Bool {
        let offset = SIMD2(target.x - feet.x, target.y - feet.y)
        guard simd_length_squared(offset) > 0 else { return true }
        let turn = atan2f(offset.y, offset.x) - yaw
        return abs(atan2f(sinf(turn), cosf(turn))) <= lineFacingRadians
    }
}
