// `Game.ShakeController`: each call adds one timed entry per motor, and a motor runs at the
// strongest live entry
// (docs/skyrim/scripting/papyrus-world-reads.md#usinggamepad-and-shakecontroller).

import Foundation

nonisolated public struct ControllerShakeQueue: Equatable, Sendable {
    nonisolated struct Entry: Equatable, Sendable {
        var strength: Float
        var seconds: Float
    }

    private(set) var small: [Entry] = []
    private(set) var big: [Entry] = []

    public init() {}

    public var isEmpty: Bool {
        small.isEmpty && big.isEmpty
    }

    /// Strengths are kept from 0 to 1. A duration of 0 or less shakes for one update.
    public mutating func add(small smallStrength: Float, big bigStrength: Float, duration: Float) {
        let seconds = duration.isFinite ? duration : 0
        small.append(Entry(strength: Self.unit(smallStrength), seconds: seconds))
        big.append(Entry(strength: Self.unit(bigStrength), seconds: seconds))
    }

    /// The motors for this update, then each entry's time drops by `seconds`. An entry with
    /// no more time than one update counts for it and goes. A paused game runs the motors at
    /// 0; an update with no time changes nothing.
    public mutating func step(seconds: Float, paused: Bool) -> SoundRumble {
        guard seconds > 0 else { return .silent }
        let motors = SoundRumble(
            small: small.map(\.strength).max() ?? 0, big: big.map(\.strength).max() ?? 0
        )
        small = Self.countDown(small, by: seconds)
        big = Self.countDown(big, by: seconds)
        return paused ? .silent : motors
    }

    private static func countDown(_ entries: [Entry], by seconds: Float) -> [Entry] {
        entries.compactMap { entry in
            guard entry.seconds > seconds else { return nil }
            return Entry(strength: entry.strength, seconds: entry.seconds - seconds)
        }
    }

    private static func unit(_ value: Float) -> Float {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}
