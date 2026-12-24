// The bound the game culls a particle system by: measured from the live particles, spread
// over several updates. See docs/skyrim/rendering/particles.md#the-bound.

import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import simd

nonisolated struct ParticleBound: Sendable {
    private static let particlesPerPart = 50

    /// The boxes of the last updates, oldest first. A part that met no particle is nil.
    private var parts: [ModelBounds?] = []
    private var start = 0

    /// The sphere around the box of the parts; nil with none measured.
    var sphere: (centre: SIMD3<Float>, radius: Float)? {
        let boxes = parts.compactMap(\.self)
        guard let first = boxes.first else { return nil }
        let box = boxes.dropFirst().reduce(first) { $0.joined(with: $1) }
        return ((box.min + box.max) / 2, simd_distance(box.min, box.max) / 2)
    }

    /// Measures one part of the particles. Without a bound modifier all of them are measured.
    mutating func measure(
        _ particles: [SimulatedParticle], modifiers: [ParticleModifier], capacity: Int
    ) {
        guard !particles.isEmpty else {
            parts = []
            return
        }
        let count = Self.partCount(
            skip: Self.skip(of: modifiers), live: particles.count, capacity: capacity
        )
        start = (start + 1) % count
        parts.append(Self.box(of: particles, from: start, by: count))
        parts.removeFirst(max(parts.count - count, 0))
    }

    /// Measures all particles at once, after they moved with their system.
    mutating func restart(with particles: [SimulatedParticle]) {
        parts = particles.isEmpty ? [] : [Self.box(of: particles, from: 0, by: 1)]
    }

    static func partCount(skip: UInt16, live: Int, capacity: Int) -> Int {
        let allowed = skip == .max ? capacity / particlesPerPart + 1 : Int(skip)
        return max(min(allowed, live / particlesPerPart + 1), 1)
    }

    private static func skip(of modifiers: [ParticleModifier]) -> UInt16 {
        for modifier in modifiers {
            if case let .boundUpdate(skip) = modifier.kind {
                return skip
            }
        }
        return 1
    }

    private static func box(
        of particles: [SimulatedParticle], from start: Int, by step: Int
    ) -> ModelBounds? {
        var box: ModelBounds?
        for index in stride(from: start, to: particles.count, by: step) {
            guard let part = particles[index].box else { continue }
            box = box?.joined(with: part) ?? part
        }
        return box
    }
}

nonisolated extension ModelBounds {
    fileprivate func joined(with other: ModelBounds) -> ModelBounds {
        ModelBounds(min: simd_min(min, other.min), max: simd_max(max, other.max))
    }
}

nonisolated extension SimulatedParticle {
    /// The box of its trail points, or of its place and its radius without a trail.
    fileprivate var box: ModelBounds? {
        guard let trail else {
            return ModelBounds(min: position - radius, max: position + radius)
        }
        guard let first = trail.points.first?.position else { return nil }
        return trail.points.dropFirst().reduce(ModelBounds(min: first, max: first)) {
            $0.joined(with: ModelBounds(min: $1.position, max: $1.position))
        }
    }
}
