// Particle modifiers that push, stop, or wrap particles: the bomb force, the
// planar and spherical colliders, and the recycle bound. Positions and axes are
// in the particle system's own space. Semantics: docs/skyrim/formats/nif-particles.md.

import Foundation
public import simd

/// `NiPSysBombModifier`: a push away from (or, with a negative `deltaV`, towards)
/// the bomb object.
nonisolated public struct ParticleBomb: Equatable, Sendable {
    /// nif.xml `DecayType`.
    public enum Decay: UInt32, Equatable, Sendable {
        case none = 0
        case linear = 1
        case exponential = 2
    }

    /// nif.xml `SymmetryType`.
    public enum Symmetry: UInt32, Equatable, Sendable {
        case spherical = 0
        case cylindrical = 1
        case planar = 2
    }

    public let position: SIMD3<Float>
    /// Unit length, or zero when the file stores none.
    public let axis: SIMD3<Float>
    /// The distance over which the push fades.
    public let decay: Float
    /// Units per second the push adds to a particle's speed each second.
    public let deltaV: Float
    public let decayType: Decay
    public let symmetry: Symmetry

    public init(
        position: SIMD3<Float>, axis: SIMD3<Float>, decay: Float, deltaV: Float,
        decayType: Decay, symmetry: Symmetry
    ) {
        self.position = position
        self.axis = simd_length_squared(axis) > 0 ? simd_normalize(axis) : .zero
        self.decay = decay
        self.deltaV = deltaV
        self.decayType = decayType
        self.symmetry = symmetry
    }

    /// The bomb with `transform` applied, for a system placed in the world.
    public func transformed(by transform: float4x4) -> ParticleBomb {
        let moved = transform * SIMD4(position, 1)
        let turned = transform * SIMD4(axis, 0)
        return ParticleBomb(
            position: SIMD3(moved.x, moved.y, moved.z), axis: SIMD3(turned.x, turned.y, turned.z),
            decay: decay, deltaV: deltaV, decayType: decayType, symmetry: symmetry
        )
    }

    /// The bomb in a system drawn at `scale`.
    public func scaled(by scale: Float) -> ParticleBomb {
        ParticleBomb(
            position: position, axis: axis, decay: decay * scale, deltaV: deltaV * scale,
            decayType: decayType, symmetry: symmetry
        )
    }

    /// The change in velocity per second for a particle at `point`.
    public func acceleration(at point: SIMD3<Float>) -> SIMD3<Float> {
        let offset = point - position
        let direction: SIMD3<Float> = switch symmetry {
        case .spherical: offset
        case .cylindrical: offset - axis * simd_dot(offset, axis)
        case .planar: axis * (simd_dot(offset, axis) < 0 ? -1 : 1)
        }
        let distance = symmetry == .planar ? abs(simd_dot(offset, axis)) : simd_length(direction)
        // The cutoff uses the full distance, whatever the shape.
        let isInReach = decayType == .none || simd_length(offset) <= decay
        guard isInReach, simd_length_squared(direction) > 1e-12 else { return .zero }
        return simd_normalize(direction) * deltaV * falloff(distance)
    }

    private func falloff(_ distance: Float) -> Float {
        guard decay > 0 else { return decayType == .none ? 1 : 0 }
        return switch decayType {
        case .none: 1
        case .linear: max(0, 1 - distance / decay)
        case .exponential: exp(-distance / decay)
        }
    }
}

/// One `NiPSysPlanarCollider` or `NiPSysSphericalCollider`.
nonisolated public struct ParticleCollider: Equatable, Sendable {
    public enum Shape: Equatable, Sendable {
        /// A rectangle: its centre, and its two half axes along its sides.
        case plane(center: SIMD3<Float>, halfX: SIMD3<Float>, halfY: SIMD3<Float>)
        case sphere(center: SIMD3<Float>, radius: Float)
    }

    /// The share of its whole speed that a particle keeps.
    public let bounce: Float
    public let diesOnCollide: Bool
    public let shape: Shape
    /// The collider object and the nodes above it, lowercased, nearest first.
    public var objectNodes: [String] = []

    public init(bounce: Float, diesOnCollide: Bool, shape: Shape) {
        self.bounce = bounce
        self.diesOnCollide = diesOnCollide
        self.shape = shape
    }

    /// The collider with `transform` applied, for a system placed in the world.
    public func transformed(by transform: float4x4) -> ParticleCollider {
        func point(_ value: SIMD3<Float>) -> SIMD3<Float> {
            let moved = transform * SIMD4(value, 1)
            return SIMD3(moved.x, moved.y, moved.z)
        }
        func vector(_ value: SIMD3<Float>) -> SIMD3<Float> {
            let moved = transform * SIMD4(value, 0)
            return SIMD3(moved.x, moved.y, moved.z)
        }
        return switch shape {
        case let .plane(center, halfX, halfY):
            ParticleCollider(
                bounce: bounce, diesOnCollide: diesOnCollide,
                shape: .plane(center: point(center), halfX: vector(halfX), halfY: vector(halfY))
            )
        case let .sphere(center, radius):
            ParticleCollider(
                bounce: bounce, diesOnCollide: diesOnCollide,
                shape: .sphere(
                    center: point(center),
                    radius: radius * simd_length(vector([1, 0, 0]))
                )
            )
        }
    }

    /// Where a step first meets the surface.
    public struct Contact: Equatable, Sendable {
        /// The part of the step before the contact, 0 to 1.
        public let time: Float
        public let position: SIMD3<Float>
        public let normal: SIMD3<Float>
    }

    /// How near to a surface a particle counts as on it.
    private static let tolerance: Float = 0.001

    /// The velocity after a hit: mirrored at the surface, then all of it times the bounce.
    public func bounced(_ velocity: SIMD3<Float>, off normal: SIMD3<Float>) -> SIMD3<Float> {
        (velocity - normal * (2 * simd_dot(velocity, normal))) * bounce
    }

    /// Both sides of a plane collide, and a sphere also from inside.
    public func contact(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Contact? {
        switch shape {
        case let .plane(center, halfX, halfY):
            let normal = simd_cross(halfX, halfY)
            guard simd_length_squared(normal) > 1e-12 else { return nil }
            let unit = simd_normalize(normal)
            func inside(_ point: SIMD3<Float>) -> Bool {
                abs(simd_dot(point - center, halfX)) < simd_length_squared(halfX)
                    && abs(simd_dot(point - center, halfY)) < simd_length_squared(halfY)
            }
            let before = simd_dot(start - center, unit)
            if abs(before) <= Self.tolerance, inside(start) {
                return Contact(time: 0, position: start, normal: unit)
            }
            let after = simd_dot(end - center, unit)
            guard before * after < 0, abs(after) > Self.tolerance else { return nil }
            let time = before / (before - after)
            let point = start + (end - start) * time
            return inside(point) ? Contact(time: time, position: point, normal: unit) : nil
        case let .sphere(center, radius):
            guard let time = Self.sphereTime(from: start - center, along: end - start, radius)
            else { return nil }
            let point = start + (end - start) * time
            return Contact(time: time, position: point, normal: (point - center) / radius)
        }
    }

    /// When a path meets the sphere around the origin: the near side from outside, the far
    /// side from inside. A start on the surface never hits.
    private static func sphereTime(
        from start: SIMD3<Float>, along path: SIMD3<Float>, _ radius: Float
    ) -> Float? {
        let outside = simd_length_squared(start) - radius * radius
        let length = simd_length_squared(path)
        let towards = simd_dot(start, path)
        let root = towards * towards - length * outside
        guard
            abs(outside) > tolerance, length > 0, root >= 0,
            outside < 0 || towards < 0 else { return nil }
        let time = (-towards + (outside > 0 ? -root.squareRoot() : root.squareRoot())) / length
        return time <= 1 ? time : nil
    }
}

/// `BSPSysRecycleBoundModifier`: particles that leave the box come back in on the
/// other side, so a camera-attached system keeps the view filled. The box is axis
/// aligned in the system's space.
nonisolated public struct ParticleRecycleBound: Equatable, Sendable {
    /// The box's lowest corner: the bound object's position plus the offset.
    public let minimum: SIMD3<Float>
    /// The box's size on each axis; zero turns the wrap off on that axis.
    public let size: SIMD3<Float>

    /// `point` moved back into the box by whole box sizes.
    public func wrapped(_ point: SIMD3<Float>) -> SIMD3<Float> {
        var result = point
        for axis in 0 ..< 3 where size[axis] > 0 {
            let offset = result[axis] - minimum[axis]
            result[axis] = minimum[axis] + offset - (offset / size[axis])
                .rounded(.down) * size[axis]
        }
        return result
    }
}
