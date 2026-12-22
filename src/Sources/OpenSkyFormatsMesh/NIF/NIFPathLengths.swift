// The arc lengths of a path with constant velocity, and the place at a share of the length
// (docs/skyrim/formats/nif-controllers.md#the-place-on-a-path).

import simd

nonisolated struct NIFPathLengths: Equatable, Sendable {
    /// The Gauss-Legendre places in a segment, and the weight of each.
    private static let samples: [(place: Float, weight: Float)] = [
        (0.0469101, 0.1184634), (0.2307653, 0.2393143), (0.5, 0.2844444),
        (0.7692347, 0.2393143), (0.9530899, 0.1184634)
    ]
    static let longestError: Float = 0.0001
    static let mostSteps = 32

    /// The path's length at the end of each segment.
    let ends: [Float]

    var total: Float {
        ends.last ?? 0
    }

    init(points: [NIFKey<SIMD3<Float>>]) {
        var sum: Float = 0
        ends = zip(points, points.dropFirst()).map { from, to in
            sum += Self.length(from, to, upTo: 1)
            return sum
        }
    }

    func length(of segment: Int) -> Float {
        ends[segment] - start(of: segment)
    }

    private func start(of segment: Int) -> Float {
        segment > 0 ? ends[segment - 1] : 0
    }

    /// The segment and the share of its curve at `fraction` of the whole length; nil for a
    /// path with no segment.
    func place(
        atFraction fraction: Float, of points: [NIFKey<SIMD3<Float>>]
    ) -> (index: Int, local: Float)? {
        guard !ends.isEmpty else { return nil }
        let target = total * fraction
        let index = ends.firstIndex { $0 >= target } ?? ends.count - 1
        let wanted = target - start(of: index)
        let whole = length(of: index)
        guard whole > 0 else { return (index, 0) }
        let (from, to) = (points[index], points[index + 1])
        var local = wanted / whole
        for _ in 0 ..< Self.mostSteps {
            let error = Self.length(from, to, upTo: local) - wanted
            guard abs(error) > Self.longestError else { break }
            let speed = simd_length(NIFKeySampler.slope(from, to, local))
            guard speed > 0 else { break }
            local -= error / speed
        }
        return (index, local)
    }

    /// The length of the curve from one point to a share of the way to the next.
    private static func length(
        _ from: NIFKey<SIMD3<Float>>, _ to: NIFKey<SIMD3<Float>>, upTo share: Float
    ) -> Float {
        share * samples.reduce(0) { sum, sample in
            sum + sample.weight * simd_length(NIFKeySampler.slope(from, to, share * sample.place))
        }
    }
}
