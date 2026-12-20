// The game's rain and snow box: a fixed grid of particles in layers that scrolls with
// the fall and the wind and wraps around a box ahead of the camera. Pure.
// See docs/skyrim/sky/precipitation.md.

import OpenSkyFormatsCore
import simd

/// One particle as drawn this frame.
nonisolated public struct PrecipitationPoint: Equatable, Sendable {
    public let position: SIMD3<Float>
    /// Radians the quad is turned by.
    public let turn: Float
    /// The texture cell index.
    public let cell: Int
    public let alpha: Float
}

nonisolated public struct PrecipitationGrid: Equatable, Sendable {
    public static let particlesPerSide = 10
    public static let layerCount = 10
    /// Units of wind push per unit of the weather's wind speed.
    public static let windScale: Float = 500
    /// A rain streak runs back along the velocity for this many seconds.
    public static let streakSeconds: Float = 1.0 / 15.0

    struct Particle: Equatable {
        /// Inside the box, from 0 to the box size on each axis.
        let position: SIMD3<Float>
        let turn: Float
        let offset: Float
        let cell: Int
    }

    public let particles: PrecipitationParticles
    let points: [Particle]
    let layerOffsets: [SIMD3<Float>]
    /// How far the box has scrolled, wrapped by the box size.
    public private(set) var scroll = SIMD3<Float>.zero
    /// Radians every particle has spun since the start, wrapped at a full turn.
    public private(set) var spin: Float = 0

    /// Built once: a 10 x 10 x 10 grid with each point moved up to half a cell, and ten
    /// layers with their own offset of up to one box.
    public init(particles: PrecipitationParticles, seed: UInt64) {
        self.particles = particles
        var random = SplitMix64(seed: seed)
        let side = Self.particlesPerSide
        let box = particles.boxSize
        let cellSize = box / Float(side - 1)
        let cells = particles.look.map { $0.columns * $0.rows } ?? 1
        let spinRange = particles.spinRange * .pi / 180
        var points: [Particle] = []
        points.reserveCapacity(side * side * side)
        for x in 0 ..< side {
            for y in 0 ..< side {
                for z in 0 ..< side {
                    let jitter = SIMD3(
                        random.unitFloat() - 0.5, random.unitFloat() - 0.5,
                        random.unitFloat() - 0.5
                    ) * cellSize
                    let grid = SIMD3(Float(x), Float(y), Float(z)) * cellSize + jitter
                    let spread = particles.centreOffset.y - particles.centreOffset.x
                    points.append(Particle(
                        position: Self.wrapped(grid, box: box),
                        turn: random.unitFloat() * spinRange,
                        offset: random.unitFloat() * spread,
                        cell: Int(random.next(upperBound: UInt64(cells)))
                    ))
                }
            }
        }
        self.points = points
        layerOffsets = (0 ..< Self.layerCount).map { _ in
            SIMD3(random.unitFloat(), random.unitFloat(), random.unitFloat()) * box
        }
    }

    /// The wind along the sky's wind direction plus the fall downwards.
    public static func velocity(fallSpeed: Float, wind: WindState) -> SIMD3<Float> {
        let push = wind.direction * wind.speed * windScale
        return SIMD3(push.x, push.y, -fallSpeed)
    }

    public mutating func advance(deltaTime: Float, velocity: SIMD3<Float>) {
        guard deltaTime.isFinite, deltaTime > 0 else { return }
        scroll = Self.wrapped(scroll + velocity * deltaTime, box: particles.boxSize)
        let turn = 2 * Float.pi
        spin = (spin + particles.spinSpeed * .pi / 180 * deltaTime)
            .truncatingRemainder(dividingBy: turn)
    }

    /// The box centre: half a box ahead of the eye along the view.
    public func centre(eye: SIMD3<Float>, forward: SIMD3<Float>) -> SIMD3<Float> {
        let length = simd_length(forward)
        let ahead = length > 1e-5 ? forward / length : .zero
        return eye + ahead * (particles.boxSize * 0.5)
    }

    /// The particles of `ceil(density)` layers, at most ten, each layer `i` at alpha
    /// `saturate(density - i)`. Positions stay fixed in the world while the box moves.
    public func drawnPoints(centre: SIMD3<Float>, density: Float) -> [PrecipitationPoint] {
        let layers = min(Int(density.rounded(.up)), Self.layerCount)
        guard layers > 0 else { return [] }
        let box = particles.boxSize
        let corner = centre - SIMD3(repeating: box * 0.5)
        var result: [PrecipitationPoint] = []
        result.reserveCapacity(layers * points.count)
        for layer in 0 ..< layers {
            let alpha = simd_clamp(density - Float(layer), 0, 1)
            let shift = layerOffsets[layer] + scroll - corner
            for point in points {
                let turn = point.turn + spin
                let offset = SIMD3(cos(turn), sin(turn), 0) * point.offset
                let local = Self.wrapped(point.position + shift, box: box)
                result.append(PrecipitationPoint(
                    position: corner + local + offset, turn: turn, cell: point.cell,
                    alpha: alpha
                ))
            }
        }
        return result
    }

    static func wrapped(_ value: SIMD3<Float>, box: Float) -> SIMD3<Float> {
        let remainder = SIMD3(
            value.x.truncatingRemainder(dividingBy: box),
            value.y.truncatingRemainder(dividingBy: box),
            value.z.truncatingRemainder(dividingBy: box)
        )
        return remainder.replacing(with: remainder + box, where: remainder .< 0)
    }
}
