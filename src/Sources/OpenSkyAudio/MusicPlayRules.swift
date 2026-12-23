// The game's rules for switching, ducking, stopping, and looping music
// (docs/skyrim/audio/music.md#the-games-music-list).

import Foundation

nonisolated public enum MusicPlayRules {
    /// The built-in "no music" entry of the game's list has this priority.
    public static let noMusicPriority = 100
    /// A type without `PNAM`.
    public static let defaultPriority = 50
    /// A stop fades over the outgoing type's `WNAM`, but never less than this.
    public static let minimumStopFadeSeconds: Float = 4
    public static let duckFadeSeconds: Float = 1
    public static let unduckFadeSeconds: Float = 4
    public static let finaleFadeOutSeconds: Float = 6
    public static let finaleFadeInSeconds: Float = 3
    /// No music fade is shorter than this.
    public static let shortestFadeSeconds: Float = 0.1
    /// -40 dB: a fade-out ends here and the sound stops, and a finale starts here.
    public static let quietGain: Float = 0.01
    /// A loop jump or a cue point acts this close to its time.
    public static let windowSeconds = 0.05

    /// The game keeps only the low byte of `PNAM`'s priority.
    public static func priority(_ authored: Int?) -> Int {
        authored.map { $0 & 0xFF } ?? defaultPriority
    }

    /// The fade of a type that stops: its `WNAM`, at least 4 s.
    public static func stopFadeSeconds(fadeDuration: Float?) -> Float {
        max(fadeDuration ?? 0, minimumStopFadeSeconds)
    }

    /// The gain of a track ducked by `ducking` hundredths of a dB: the level is capped
    /// at -100 dB and the gain is 10^(level / 2000).
    public static func duckedGain(ducking: Float) -> Float {
        let level = -min(max(ducking, 0), 10000)
        return Float(pow(10, Double(level) / 2000))
    }

    /// A type with "Does Not Queue" joins only when it beats the top entry.
    public static func admits(priority: Int, doesNotQueue: Bool, topPriority: Int) -> Bool {
        !doesNotQueue || priority < topPriority
    }

    /// The first cue point after `position`, in seconds; nil when none is left.
    public static func nextCuePoint(after position: Double, cuePoints: [Float]) -> Double? {
        cuePoints.map(Double.init).filter { $0 > position }.min()
    }
}

/// `LNAM`: jumps back to the loop begin near the loop end, `count` times.
nonisolated public struct MusicLoop: Equatable, Sendable {
    public let beginSeconds: Double
    public let endSeconds: Double
    public private(set) var remaining: Int

    /// Nil unless begin < end and end > 0, as the game checks when play starts.
    public init?(begin: Float, end: Float, count: Int) {
        guard begin < end, end > 0, count > 0 else { return nil }
        beginSeconds = Double(max(begin, 0))
        endSeconds = Double(end)
        remaining = count
    }

    /// True when playback at `position` should jump back; counts the pass.
    public mutating func jumps(at position: Double) -> Bool {
        guard remaining > 0, position >= endSeconds - MusicPlayRules.windowSeconds else {
            return false
        }
        remaining -= 1
        return true
    }
}
