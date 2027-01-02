// How the player on foot reaches the wished velocity: at once in first person, and late and
// over a ramp in third person. Rules: docs/skyrim/formats/movement-types.md#the-player-on-foot
// and docs/skyrim/animation/locomotion-graph.md#fast-changes-in-third-person.

import OpenSkyWorldInterface
import simd

/// Velocities are in units per second in the player's own frame, x to the right and y forward,
/// so a turn of the player takes its velocity along.
nonisolated struct PlayerFootMotion: Equatable, Sendable {
    /// How late the wish drives the body in third person, in seconds.
    static let wishDelay: Float = 0.14
    /// The ramp changes the velocity by the top speed in this many seconds.
    static let rampSeconds: Float = 0.25
    /// A wish that turns or speeds up this fast, per second, is a fast change.
    static let fastTurn: Float = 600 * .pi / 180
    static let fastSpeedChange: Float = 1000
    /// A fast change over a larger angle holds and releases the direction blend.
    static let flipAngle: Float = .pi / 3
    /// A slower wish, units per second, keeps the direction of the one before.
    static let standingSpeed: Float = 5

    private struct Wish: Equatable {
        var age: Float
        let velocity: SIMD2<Float>
    }

    /// The directions a fast change starts and ends with.
    private struct FastChange: Equatable {
        let from: SIMD2<Float>
        var to: SIMD2<Float>
        /// Seconds since the last frame with `from` and the first one with `to`.
        var startAge: Float
        var endAge: Float = 0
        var isFrozen = false

        mutating func grow(by seconds: Float) {
            startAge += seconds
            endAge += seconds
        }
    }

    private(set) var velocity = SIMD2<Float>()
    /// The direction of the last third-person wish, kept while the player stands.
    private var direction = SIMD2<Float>(0, 1)
    /// The wishes that did not drive the body yet, oldest first.
    private var wishes: [Wish] = []
    private var running: FastChange?
    private var waiting: [FastChange] = []

    /// Root motion moved the body instead.
    mutating func override(_ velocity: SIMD2<Float>) {
        self.velocity = velocity
    }

    /// Stands still at once, with the last direction kept.
    mutating func stop() {
        let kept = direction
        self = PlayerFootMotion()
        direction = kept
    }

    /// Takes the wish of one step and returns the cyclic events it sends.
    mutating func step(
        wish: SIMD2<Float>, topSpeed: Float, isThirdPerson: Bool, dt: Float
    ) -> [String] {
        guard isThirdPerson else {
            stop()
            velocity = wish
            return []
        }
        age(by: dt)
        noteChange(from: wishes.last?.velocity ?? velocity, to: wish, dt: dt)
        if wishes.isEmpty {
            wishes.append(Wish(age: dt, velocity: velocity))
        }
        wishes.append(Wish(age: 0, velocity: wish))
        while wishes.count > 1, wishes[0].age > Self.wishDelay {
            wishes.removeFirst()
        }
        let late = wishes[0].velocity
        let events = dueEvents()
        if events.contains(ActorGraphNames.cyclicCrossBlend), late != .zero {
            velocity = simd_normalize(late) * simd_length(velocity)
        } else {
            let gap = late - velocity
            let reach = topSpeed / Self.rampSeconds * dt
            let distance = simd_length(gap)
            velocity = distance <= reach ? late : velocity + gap * (reach / distance)
        }
        return events
    }

    private mutating func age(by seconds: Float) {
        for index in wishes.indices {
            wishes[index].age += seconds
        }
        running?.grow(by: seconds)
        for index in waiting.indices {
            waiting[index].grow(by: seconds)
        }
    }

    private mutating func noteChange(from old: SIMD2<Float>, to new: SIMD2<Float>, dt: Float) {
        let speed = simd_length(new)
        let speedChange = abs(speed - simd_length(old))
        let before = direction
        if speed >= Self.standingSpeed {
            direction = new / speed
        }
        let turn = Self.angle(before, direction)
        if speedChange >= Self.fastSpeedChange * dt || turn >= Self.fastTurn * dt {
            running = running ?? FastChange(from: before, to: direction, startAge: dt)
            running?.to = direction
            running?.endAge = 0
            return
        }
        guard let change = running else { return }
        running = nil
        if Self.angle(change.from, change.to) > Self.flipAngle {
            waiting.append(change)
        }
    }

    private mutating func dueEvents() -> [String] {
        var events: [String] = []
        for index in waiting.indices
            where !waiting[index].isFrozen && waiting[index].startAge > Self.wishDelay
        {
            waiting[index].isFrozen = true
            events.append(ActorGraphNames.cyclicFreeze)
        }
        if waiting.contains(where: { $0.endAge > Self.wishDelay }) {
            waiting.removeAll { $0.endAge > Self.wishDelay }
            events.append(ActorGraphNames.cyclicCrossBlend)
        }
        return events
    }

    private static func angle(_ first: SIMD2<Float>, _ second: SIMD2<Float>) -> Float {
        acosf(min(max(simd_dot(first, second), -1), 1))
    }
}
