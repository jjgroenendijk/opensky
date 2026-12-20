// Where the water ambience plays and how loud: a grid of points around the listener,
// one tested per frame, keeps the wet ones in reach. See docs/skyrim/formats/water.md#water-sound.

import Foundation
public import OpenSkyFormatsESM
import simd

/// The wet points near the listener and the place the water sound plays.
nonisolated public struct WaterSoundSampler: Equatable, Sendable {
    public static let gridSize = 8
    public static let maximumPoints = 8
    /// The copies' levels are counts of points over this.
    public static let fullCount: Float = 16
    /// The extra attenuation of copy B while copy A plays, in decibels.
    public static let secondCopyAttenuation: Float = 22

    public private(set) var points: [SIMD3<Float>] = []
    /// Nil while no point is stored.
    public private(set) var position: SIMD3<Float>?
    private var nextPoint = 0

    public init() {}

    /// One frame: tests the next grid point, drops points out of reach, and moves the
    /// place half-way to the points' average. `wetGround` gives the ground height at a
    /// point whose water is at or above the ground there, else nil. Returns the count.
    public mutating func step(
        listener: SIMD3<Float>, radius: Float, wetGround: (SIMD2<Float>) -> Float?
    ) -> Int {
        let index = nextPoint
        nextPoint = (nextPoint + 1) % (Self.gridSize * Self.gridSize)
        let spacing = 2 * radius / Float(Self.gridSize - 1)
        let point = SIMD2(
            listener.x - radius + Float(index % Self.gridSize) * spacing,
            listener.y - radius + Float(index / Self.gridSize) * spacing
        )
        if let ground = wetGround(point) {
            points.append(SIMD3(point, ground))
        }
        points.removeAll { simd_distance($0, listener) > radius }
        while points.count > Self.maximumPoints {
            points.sort { simd_distance($0, listener) < simd_distance($1, listener) }
            points.removeLast()
        }
        guard !points.isEmpty else {
            position = nil
            return 0
        }
        let average = points.reduce(SIMD3<Float>.zero, +) / Float(points.count)
        position = position.map { ($0 + average) / 2 } ?? average
        return points.count
    }

    /// The levels of copy B, and of copy A when the water has `FNAM` bit 0x04.
    public static func levels(count: Int, hasFirstCopy: Bool) -> (first: Float?, second: Float) {
        let share = min(Float(count) / fullCount, 1)
        guard hasFirstCopy else { return (nil, share) }
        return (1 - share, share * pow(10, -secondCopyAttenuation / 20))
    }
}

/// What the water sound reads from the world in one frame.
public struct WaterSoundFrame {
    public var listener: SIMD3<Float>
    public var isExterior: Bool
    /// The open sound of the water under the listener, in the load-order FormID space,
    /// and whether that water plays copy A. Nil changes nothing this frame.
    public var water: (sound: FormID, hasFirstCopy: Bool)?
    public var wetGround: (SIMD2<Float>) -> Float?

    public init(
        listener: SIMD3<Float>, isExterior: Bool, water: (sound: FormID, hasFirstCopy: Bool)?,
        wetGround: @escaping (SIMD2<Float>) -> Float?
    ) {
        self.listener = listener
        self.isExterior = isExterior
        self.water = water
        self.wetGround = wetGround
    }
}
