// Whether battle music is wanted, from the combat groups and the player's strength, and
// the switch that starts it at once and stops it after a delay
// (docs/engine/combat-strength.md#when-battle-music-plays).

import Foundation

/// A group's one-time verdict on whether its fight is fair.
nonisolated public enum CombatFairFight: Equatable, Sendable {
    case undecided
    /// The group stopped searching; the verdict comes when the timer runs out.
    case waiting(seconds: Float)
    case yes
    case no

    /// One second after the group stops searching, by the ratio of its totals.
    public static let waitSeconds: Float = 1
    /// The fight is fair when member / target strength lies strictly between these.
    public static let lowerRatio: Float = 0.5
    public static let upperRatio: Float = 2

    /// The state after `seconds`. `totals` are read only when the verdict falls.
    public func advanced(
        seconds: Float, searching: Bool, totals: () -> (members: Float, targets: Float)
    ) -> Self {
        switch self {
        case .undecided:
            return searching ? self : .waiting(seconds: Self.waitSeconds)
        case let .waiting(left):
            let remaining = left - seconds
            guard remaining <= 0 else { return .waiting(seconds: remaining) }
            let sums = totals()
            guard sums.targets > 0 else { return .no }
            let ratio = sums.members / sums.targets
            return ratio > Self.lowerRatio && ratio < Self.upperRatio ? .yes : .no
        case .yes, .no:
            return self
        }
    }
}

/// One combat group as the music decision sees it.
nonisolated public struct CombatMusicGroup: Equatable, Sendable {
    public var targetsPlayer: Bool
    public var searching = false
    public var hasTargets = true
    public var flees = false
    /// For a group that targets the player: its record of the player says unseen or lost.
    public var lostPlayer = false
    /// Cached strengths of the members the player detects that have a combat controller.
    public var detectedStrengths: [Float] = []
    /// For a group that does not target the player.
    public var fairFight = CombatFairFight.undecided
    /// The distance from the player to each live member other than the player.
    public var memberDistances: [Float] = []
    /// Whether the player detects any member.
    public var playerDetectsMember = false
    /// The group's member strength total.
    public var memberStrength: Float = 0

    public init(targetsPlayer: Bool) {
        self.targetsPlayer = targetsPlayer
    }
}

nonisolated public struct CombatMusicSettings: Equatable, Sendable {
    /// `fCombatMusicPlayerTargetedThreatRatio`: music when P / S is below it.
    public var playerTargetedRatio: Float = 2
    /// The near-combat factor: music when N > factor x P.
    public var nearCombatFactor: Float = 1
    public var nearStartDistance: Float = 2500
    public var nearKeepDistance: Float = 3500
    public var decisionSeconds: Float = 1
    public var stopSeconds: Float = 5

    public static let vanilla = Self()

    public init() {}
}

nonisolated public enum CombatMusicRule {
    /// Whether battle music is wanted. Groups go in order; the first that wants music
    /// decides. For the near-combat check, the first group in range fixes whether the
    /// player detects a member for the rest of the pass.
    public static func wanted(
        playerStrength: Float, groups: [CombatMusicGroup], musicOn: Bool,
        settings: CombatMusicSettings
    ) -> Bool {
        var nearSum: Float = 0
        var nearDetects: Bool?
        for group in groups {
            guard !group.searching, group.hasTargets, !group.flees else { continue }
            if group.targetsPlayer {
                guard !group.lostPlayer else { continue }
                if musicOn {
                    return true
                }
                let sum = group.detectedStrengths.reduce(Float(0), +)
                if sum > 0, playerStrength / sum < settings.playerTargetedRatio {
                    return true
                }
                continue
            }
            guard group.fairFight == .yes else { continue }
            if musicOn {
                if group.memberDistances.contains(where: { $0 <= settings.nearKeepDistance }) {
                    return true
                }
                continue
            }
            guard group.memberDistances.contains(where: { $0 <= settings.nearStartDistance })
            else { continue }
            let detects = nearDetects ?? group.playerDetectsMember
            nearDetects = detects
            nearSum += group.memberStrength
            if detects, nearSum > settings.nearCombatFactor * playerStrength {
                return true
            }
        }
        return false
    }
}

/// Battle music on and off: on at once when wanted, off once a stop timer that started at
/// the first loss runs out. The timer clears only on a start, so a second loss while the
/// old timer runs can stop the music almost at once.
nonisolated public struct CombatMusicSwitch: Equatable, Sendable {
    public private(set) var isOn = false
    /// Seconds since the stop timer started, or nil while it does not run.
    public private(set) var stopElapsed: Float?

    public init() {}

    /// Applies one decision made `seconds` after the last; true when the music changed.
    public mutating func decide(
        wanted: Bool, seconds: Float, settings: CombatMusicSettings
    ) -> Bool {
        if let elapsed = stopElapsed {
            stopElapsed = elapsed + seconds
        }
        if wanted {
            guard !isOn else { return false }
            isOn = true
            stopElapsed = nil
            return true
        }
        guard isOn else { return false }
        if stopElapsed == nil {
            stopElapsed = 0
            return false
        }
        guard let elapsed = stopElapsed, elapsed >= settings.stopSeconds else { return false }
        isOn = false
        return true
    }

    /// A combat reset ends the music at once.
    public mutating func reset() {
        isOn = false
        stopElapsed = nil
    }
}

/// The music decision's last inputs and result, for `state music`.
nonisolated public struct CombatMusicThreat: Equatable, Sendable {
    public var playerStrength: Float = 0
    /// The total cached strength of the enemies that target the player and that the
    /// player detects.
    public var enemyStrength: Float = 0
    /// Groups that fight without the player and whose fight is fair.
    public var fairFights = 0
    /// The player group's member strength over the player's, measured at the threat
    /// ratio interval; 100 until both are valid.
    public var threatRatio: Float = 100
    public var wanted = false
    public var musicOn = false

    public init() {}
}
