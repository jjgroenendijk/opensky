// Trap contact for Papyrus `OnTrapHitStart`, `OnTrapHit`, and `OnTrapHitStop`: the bodies of a
// trap against the characters. See docs/skyrim/physics/traps.md#trap-contact.

public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import simd

/// What the scripts of a trap hear about one contact. Lengths are Havok metres.
nonisolated public struct TrapHitDetails: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let velocity: SIMD3<Float>
    /// The Havok material number of the touched part; 0 is none.
    public let material: Int32
    /// The motion number of the body; 0 is a volume without a solid body.
    public let motionNumber: Int32
}

/// An actor a trap can hit: an upright capsule standing on `feet`.
nonisolated public struct TrapContactTarget: Equatable, Sendable {
    public let key: ReferenceKey
    public let feet: SIMD3<Float>
    public let capsule: PlayerCapsule
    /// False while the movement capsule is off, such as in a ragdoll.
    public let isCapsuleActive: Bool

    public init(
        key: ReferenceKey, feet: SIMD3<Float>, capsule: PlayerCapsule,
        isCapsuleActive: Bool = true
    ) {
        self.key = key
        self.feet = feet
        self.capsule = capsule
        self.isCapsuleActive = isCapsuleActive
    }
}

nonisolated public enum TrapContactEvent: Equatable, Sendable {
    case start(target: ReferenceKey, hit: TrapHitDetails)
    case again(target: ReferenceKey, hit: TrapHitDetails)
    case stop(target: ReferenceKey)
}

/// Tracks which trap bodies touch which actors, so contact starts, repeats, and stops once.
nonisolated public struct TrapContactTracker: Sendable {
    private struct Pair: Hashable {
        let trap: ReferenceKey
        let body: Int
        let target: ReferenceKey
    }

    /// Seconds between two `OnTrapHit` events of one pair.
    static let repeatInterval: Float = 0.5

    private var touching: [Pair: Float] = [:]
    private var lastCenters: [ReferenceKey: [Int: SIMD3<Float>]] = [:]
    private var lastFeet: [ReferenceKey: SIMD3<Float>] = [:]
    private var targetVelocities: [ReferenceKey: SIMD3<Float>] = [:]
    private var delta: Float = 0

    public init() {}

    /// Starts a frame. A pair whose actor is not in `targets`, such as a dead one, ends
    /// without an event.
    public mutating func beginFrame(targets: [TrapContactTarget], delta: Float) {
        self.delta = max(0, delta)
        targetVelocities = Dictionary(
            targets.map { ($0.key, speed(from: lastFeet[$0.key], to: $0.feet)) },
            uniquingKeysWith: { first, _ in first }
        )
        lastFeet = Dictionary(
            targets.map { ($0.key, $0.feet) }, uniquingKeysWith: { first, _ in first }
        )
        touching = touching.filter { targetVelocities[$0.key.target] != nil }
    }

    /// One frame of one trap. A body that is gone from `bodies` ends its pairs without an event.
    public mutating func step(
        trap: ReferenceKey, bodies: [Int: TrapBody], targets: [TrapContactTarget]
    ) -> [TrapContactEvent] {
        let before = lastCenters[trap] ?? [:]
        lastCenters[trap] = bodies.mapValues(\.centerOfMass)
        touching = touching.filter { $0.key.trap != trap || bodies[$0.key.body] != nil }
        var events: [TrapContactEvent] = []
        for (index, body) in bodies.sorted(by: { $0.key < $1.key }) {
            let velocity = body.velocity ?? speed(from: before[index], to: body.centerOfMass)
            for target in targets {
                let pair = Pair(trap: trap, body: index, target: target.key)
                let touch = target.isCapsuleActive
                    ? body.touch(by: target.capsule, feet: target.feet) : nil
                if let event = advance(pair, touch: touch, body: body, velocity: velocity) {
                    events.append(event)
                }
            }
        }
        return events
    }

    private mutating func advance(
        _ pair: Pair, touch: TrapBody.Touch?, body: TrapBody, velocity: SIMD3<Float>
    ) -> TrapContactEvent? {
        guard let touch else {
            return touching.removeValue(forKey: pair).map { _ in .stop(target: pair.target) }
        }
        let scale = NIFCollisionModel.havokToEngineScale
        func hit(_ velocity: SIMD3<Float>) -> TrapHitDetails {
            TrapHitDetails(
                position: touch.position / scale, velocity: velocity / scale,
                material: touch.material, motionNumber: body.motionNumber
            )
        }
        let isVolume = body.motionNumber == TrapBody.volumeMotion
        let actor = targetVelocities[pair.target] ?? .zero
        guard let since = touching[pair] else {
            touching[pair] = 0
            return .start(target: pair.target, hit: hit(isVolume ? -actor : velocity))
        }
        let elapsed = since + delta
        guard elapsed >= Self.repeatInterval else {
            touching[pair] = elapsed
            return nil
        }
        touching[pair] = 0
        let closing = Self.repeatVelocity(body: isVolume ? .zero : velocity, actor: actor)
        return .again(target: pair.target, hit: hit(closing))
    }

    /// The speed of the body without the actor's own movement along it.
    static func repeatVelocity(body: SIMD3<Float>, actor: SIMD3<Float>) -> SIMD3<Float> {
        let square = simd_length_squared(body)
        guard square > 0 else { return -actor }
        return body * (1 - simd_dot(actor, body) / square)
    }

    private func speed(from before: SIMD3<Float>?, to now: SIMD3<Float>) -> SIMD3<Float> {
        guard let before, delta > 0 else { return .zero }
        return (now - before) / delta
    }

    /// Forgets the traps that left `resident`, so they start fresh when they return.
    public mutating func retain(_ resident: Set<ReferenceKey>) {
        lastCenters = lastCenters.filter { resident.contains($0.key) }
        touching = touching.filter { resident.contains($0.key.trap) }
    }
}
