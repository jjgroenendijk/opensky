// The game's stuck check: over a sliding window, a walker that misses most of its wanted
// move is stuck. See docs/skyrim/ai/failed-paths.md#the-stuck-check.

import OpenSkyWorldInterface
import simd

/// The frames of one walker's window, with the lengths each one wanted and missed.
nonisolated struct NPCStuckCheck: Equatable, Sendable {
    /// The least time in the window, and the least share of the walker's radius it wants to go.
    static let leastSeconds: Float = 1
    static let leastRadiusShare: Float = 0.66
    /// More than this share of the wanted length missed counts as stuck.
    static let missShare: Float = 0.9
    /// The window is this much longer than the time limit, and at least `leastWindow`.
    static let extraSeconds: Float = 0.5
    static let leastWindow: Float = 2
    /// A stuck walker within its goal radius and this far above or below the goal has arrived.
    static let arrivalHeight: Float = 180

    /// How long a walker may be held, and how small a wanted move leaves its path alone.
    struct Limits: Equatable {
        var seconds: Float
        var distance: Float

        /// `rates` is nil for a walker that changes its speed at once.
        init(
            radius: Float, speed: Float = 0, wantedSpeed: Float = 0,
            rates: (acceleration: Float, deceleration: Float)? = nil
        ) {
            seconds = leastSeconds
            distance = leastRadiusShare * radius
            guard let rates, rates.acceleration > 0, rates.deceleration > 0 else { return }
            let change = wantedSpeed - speed
            let ramp = abs(change) / (change < 0 ? rates.deceleration : rates.acceleration)
            seconds = max(seconds, ramp)
            distance = max(distance, (speed + change / 2) * ramp)
        }
    }

    enum Verdict: Equatable {
        case free
        /// Held while it wanted a move longer than the distance limit.
        case stuck
        /// Held while it wanted only a small move.
        case smallMove
    }

    private struct Frame: Equatable {
        var seconds: Float
        var wanted: Float
        var missed: Float
    }

    private var frames: [Frame] = []
    /// The walker missed most of its wanted move for long enough, however small it was.
    private(set) var isHeld = false

    /// Adds one frame in which the walker wanted to go by `wanted` and went by `moved`.
    mutating func note(
        wanted: SIMD3<Float>, moved: SIMD3<Float>, seconds: Float, limits: Limits
    ) -> Verdict {
        frames.append(Frame(
            seconds: max(seconds, 0), wanted: simd_length(wanted),
            missed: simd_distance(wanted, moved)
        ))
        let window = max(limits.seconds + Self.extraSeconds, Self.leastWindow)
        var time = frames.reduce(0) { $0 + $1.seconds }
        var dropped = 0
        while dropped < frames.count, time - frames[dropped].seconds > window {
            time -= frames[dropped].seconds
            dropped += 1
        }
        frames.removeFirst(dropped)
        let wantedLength = frames.reduce(0) { $0 + $1.wanted }
        let missedLength = frames.reduce(0) { $0 + $1.missed }
        isHeld = time > limits.seconds && missedLength > Self.missShare * wantedLength
        guard isHeld else { return .free }
        return wantedLength > limits.distance ? .stuck : .smallMove
    }

    mutating func clear() {
        frames = []
        isHeld = false
    }

    /// The zone the next request avoids: one radius beyond the wanted place, away from where
    /// the walker really is.
    static func zone(
        feet: SIMD3<Float>, wantedPlace: SIMD3<Float>, radius: Float
    ) -> NavigationAvoidZone? {
        let miss = wantedPlace - feet
        guard simd_length(miss) > 0 else { return nil }
        return NavigationAvoidZone(
            center: wantedPlace + simd_normalize(miss) * radius, radius: radius,
            cost: NPCActorAvoidance.stuckCost
        )
    }
}
