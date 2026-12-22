// The direction and the bend of an `NiPathInterpolator` path at a fraction of its length,
// with the smoothing that blends a segment's ends into its neighbours
// (docs/skyrim/formats/nif-controllers.md#node-controller-rules).

import Foundation
import simd

nonisolated extension NIFPath {
    /// The step, as a share of `range`, used to measure a direction or a bend.
    static let measureShare: Float = 0.001
    private var measureStep: Float {
        Self.measureShare * (range.upperBound - range.lowerBound)
    }

    /// Samples used to find the path's largest bend.
    static let curvatureSamples = 128

    /// The segment between two path points that holds `fraction`, and the share of its curve.
    func segment(atFraction fraction: Float) -> (index: Int, local: Float)? {
        guard points.count > 1 else { return nil }
        let fraction = clamped(fraction)
        if let lengths {
            return lengths.place(atFraction: fraction, of: points)
        }
        let index = points.indices.dropFirst().first { points[$0].time >= fraction }
            ?? points.count - 1
        let start = points[index - 1].time
        let span = points[index].time - start
        return (index - 1, span > 0 ? simd_clamp((fraction - start) / span, 0, 1) : 1)
    }

    /// The unit direction of travel at `fraction`. With smoothing s and the allow-flip flag,
    /// the first and last s of each segment lean toward the neighbour's direction.
    func tangent(atFraction fraction: Float) -> SIMD3<Float>? {
        guard let base = rawTangent(atFraction: fraction) else { return nil }
        let smoothing = interpolator.smoothing
        guard
            interpolator.allowsFlip, smoothing > 0,
            let segment = segment(atFraction: fraction)
        else { return base }
        let step = measureStep
        var neighbour: SIMD3<Float>?
        var weight: Float = 0
        if segment.local <= smoothing, segment.index > 0 {
            neighbour = rawTangent(atFraction: fraction - segment.local * span(segment) - step)
            weight = (smoothing - segment.local) * 0.5 / smoothing
        } else if segment.local >= 1 - smoothing, segment.index < points.count - 2 {
            let toEnd = (1 - segment.local) * span(segment)
            neighbour = rawTangent(atFraction: fraction + toEnd + step)
            weight = (smoothing - (1 - segment.local)) * 0.5 / smoothing
        }
        guard let neighbour, weight > 0 else { return base }
        let mixed = simd_mix(base, neighbour, SIMD3(repeating: weight))
        return simd_length_squared(mixed) > 1e-12 ? simd_normalize(mixed) : base
    }

    /// The signed bend about +Z at `fraction`: the change of heading per unit of length.
    func curvature(atFraction fraction: Float) -> Float {
        let step = measureStep * 5
        guard
            let behind = tangent(atFraction: fraction - step),
            let ahead = tangent(atFraction: fraction + step),
            let from = position(atFraction: fraction - step),
            let to = position(atFraction: fraction + step)
        else { return 0 }
        let distance = simd_distance(from, to)
        guard distance > 1e-6 else { return 0 }
        return Self.headingChange(from: behind, to: ahead) / distance
    }

    /// The largest bend along the path, the scale a bank is measured against.
    func largestCurvature() -> Float {
        let step = (range.upperBound - range.lowerBound) / Float(Self.curvatureSamples)
        return (0 ... Self.curvatureSamples).reduce(0) { largest, sample in
            max(largest, abs(curvature(atFraction: range.lowerBound + Float(sample) * step)))
        }
    }

    /// The part of `range` one segment covers.
    private func span(_ segment: (index: Int, local: Float)) -> Float {
        if let lengths {
            return lengths.total > 0 ? lengths.length(of: segment.index) / lengths.total : 0
        }
        return points[segment.index + 1].time - points[segment.index].time
    }

    private func rawTangent(atFraction fraction: Float) -> SIMD3<Float>? {
        let step = measureStep
        guard
            let behind = position(atFraction: fraction - step),
            let ahead = position(atFraction: fraction + step)
        else { return nil }
        let direction = ahead - behind
        return simd_length_squared(direction) > 1e-12 ? simd_normalize(direction) : nil
    }

    /// Signed change of heading about +Z between two path steps, radians.
    static func headingChange(from first: SIMD3<Float>, to second: SIMD3<Float>) -> Float {
        let crossZ = first.x * second.y - first.y * second.x
        let dot = first.x * second.x + first.y * second.y
        return atan2(crossZ, dot)
    }
}
