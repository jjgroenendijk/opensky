// Time that passes at once, in a rest or a fast travel
// (docs/skyrim/actors/unloaded-actors.md#time-skips).

import OpenSkyFormatsCore

nonisolated public struct PackageTimeSkip: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case rest
        case travel
    }

    /// A Low actor may start at a "Must Complete" package after a skip longer than this.
    static let longSeconds: Float = 900

    public let kind: Kind
    /// How long a walk goes on. A rest counts game seconds here.
    public let walkSeconds: Float
    /// The real seconds a Wait and a Patrol count.
    public let timerSeconds: Float
    public let gameSeconds: Double

    static func rest(gameSeconds: Double, timescale: Float) -> PackageTimeSkip {
        PackageTimeSkip(
            kind: .rest, walkSeconds: Float(gameSeconds),
            timerSeconds: Float(gameSeconds) / max(timescale, 1), gameSeconds: gameSeconds
        )
    }

    static func travel(seconds: Float, timescale: Float) -> PackageTimeSkip {
        PackageTimeSkip(
            kind: .travel, walkSeconds: seconds, timerSeconds: seconds,
            gameSeconds: Double(seconds * max(timescale, 1))
        )
    }
}
