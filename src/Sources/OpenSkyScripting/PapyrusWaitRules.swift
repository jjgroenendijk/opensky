// How the game counts a script's waits (docs/skyrim/ui/main-menu.md#title-timing).

import Foundation

nonisolated enum PapyrusWaitRules {
    /// The shortest real-time update interval, which a value of 0 or less also becomes.
    static let shortestUpdateMilliseconds = 33

    /// A `RegisterForUpdate` interval in seconds: whole milliseconds, from 33 ms to one day.
    static func updateIntervalSeconds(_ seconds: Double) -> Double {
        guard seconds.isFinite, seconds > 0 else {
            return Double(shortestUpdateMilliseconds) / 1000
        }
        let milliseconds = min(seconds * 1000, Double(longestWaitMilliseconds)).rounded(.towardZero)
        return max(milliseconds, Double(shortestUpdateMilliseconds)) / 1000
    }

    /// A `RegisterForUpdateGameTime` interval in hours: at least one game minute, then cut
    /// to whole thousandths of a day (0.024 hours). Below one step it is 0, due at once.
    static func updateIntervalGameHours(_ hours: Double) -> Double {
        let asked = hours.isFinite ? max(hours, 1.0 / 60) : 0
        return (asked * 1000 / 24).rounded(.towardZero) * 24 / 1000
    }

    /// The longest `Utility.Wait`, in milliseconds.
    static let longestWaitMilliseconds: Double = 86_400_000
    /// The most real time one script update adds to a wait.
    static let longestUpdateSeconds = 0.166

    /// A wait's length in seconds: whole milliseconds, cut toward zero, at most a day.
    /// Nil when the call returns at once, for 0 or less.
    static func realWait(seconds: Float) -> Double? {
        let milliseconds = min(
            (Double(seconds) * 1000).rounded(.towardZero),
            longestWaitMilliseconds
        )
        guard milliseconds > 0 else { return nil }
        return milliseconds / 1000
    }

    /// What a frame adds to the script clock: its time cut to whole milliseconds, so the
    /// clock runs a little slow.
    static func clockSeconds(frame delta: Float) -> Float {
        guard delta.isFinite, delta > 0 else { return 0 }
        return (delta * 1000).rounded(.towardZero) / 1000
    }

    /// The real time one update adds to the waits: never below 0, never above 166 ms.
    static func countedSeconds(_ delta: Double) -> Double {
        guard delta.isFinite, delta > 0 else { return 0 }
        return min(delta, longestUpdateSeconds)
    }

    /// The game's wait counter for game time: thousandths of a game day, cut toward zero.
    static func gameDayThousandths(days: Double) -> Int {
        guard days.isFinite else { return 0 }
        return Int((days * 1000).rounded(.towardZero))
    }
}
