// Samples NIF animation keys at a time: a quadratic key as a cubic curve through its
// tangents, every other type linearly (docs/skyrim/formats/nif-sequences.md).

import Foundation
public import simd

nonisolated public enum NIFKeySampler {
    /// The keyed value at `time`: the first key before it, the last key after it.
    /// Nil for no keys.
    public static func sample<Value>(
        _ keys: [NIFKey<Value>],
        at time: Float,
        mix: (Value, Value, Float) -> Value
    ) -> Value? {
        sampleKeys(keys, at: time) { mix($0.value, $1.value, $2) }
    }

    private static func sampleKeys<Value>(
        _ keys: [NIFKey<Value>],
        at time: Float,
        mix: (NIFKey<Value>, NIFKey<Value>, Float) -> Value
    ) -> Value? {
        guard let first = keys.first, let last = keys.last else { return nil }
        guard time > first.time else { return first.value }
        guard time < last.time else { return last.value }
        let upper = keys.firstIndex { $0.time >= time } ?? keys.count - 1
        let lower = keys[upper - 1]
        let span = keys[upper].time - lower.time
        let fraction = span > 0 ? (time - lower.time) / span : 1
        return mix(lower, keys[upper], fraction)
    }

    public static func float(_ keys: [NIFKey<Float>], at time: Float) -> Float? {
        sampleKeys(keys, at: time, mix: between)
    }

    public static func vector(_ keys: [NIFKey<SIMD3<Float>>], at time: Float) -> SIMD3<Float>? {
        sampleKeys(keys, at: time, mix: between)
    }

    /// The value `fraction` of the way from one key to the next.
    static func between(_ from: NIFKey<Float>, _ to: NIFKey<Float>, _ fraction: Float) -> Float {
        guard let start = from.tangents?.leaving, let end = to.tangents?.arriving else {
            return from.value + (to.value - from.value) * fraction
        }
        let curve = CurveWeights(at: fraction)
        return from.value * curve.from + start * curve.leaving
            + to.value * curve.to + end * curve.arriving
    }

    static func between(
        _ from: NIFKey<SIMD3<Float>>, _ to: NIFKey<SIMD3<Float>>, _ fraction: Float
    ) -> SIMD3<Float> {
        guard let start = from.tangents?.leaving, let end = to.tangents?.arriving else {
            return simd_mix(from.value, to.value, SIMD3(repeating: fraction))
        }
        let curve = CurveWeights(at: fraction)
        let left = from.value * curve.from + start * curve.leaving
        return left + to.value * curve.to + end * curve.arriving
    }

    /// How fast the value changes `fraction` of the way from one key to the next, per whole span.
    static func slope(
        _ from: NIFKey<SIMD3<Float>>, _ to: NIFKey<SIMD3<Float>>, _ fraction: Float
    ) -> SIMD3<Float> {
        let change = to.value - from.value
        guard let start = from.tangents?.leaving, let end = to.tangents?.arriving else {
            return change
        }
        let square = fraction * fraction
        let ends = start * (3 * square - 4 * fraction + 1) + end * (3 * square - 2 * fraction)
        return change * (6 * (fraction - square)) + ends
    }

    /// The cubic Hermite weights of two keys and their tangents.
    private struct CurveWeights {
        let from: Float
        let leaving: Float
        let to: Float
        let arriving: Float

        init(at fraction: Float) {
            let square = fraction * fraction
            let cube = square * fraction
            to = 3 * square - 2 * cube
            from = 1 - to
            leaving = cube - 2 * square + fraction
            arriving = cube - square
        }
    }

    /// How many straight pieces stand for one curved span.
    static let curvePieces = 8

    /// The same animation in keys a linear sampler can play: each curved span is cut into
    /// `curvePieces` straight ones.
    static func straightened(_ keys: [NIFKey<SIMD3<Float>>]) -> [NIFKey<SIMD3<Float>>] {
        guard keys.contains(where: { $0.tangents != nil }), let first = keys.first else {
            return keys
        }
        var result = [NIFKey(time: first.time, value: first.value)]
        for (from, to) in zip(keys, keys.dropFirst()) {
            for piece in 1 ... curvePieces {
                let fraction = Float(piece) / Float(curvePieces)
                result.append(NIFKey(
                    time: from.time + (to.time - from.time) * fraction,
                    value: between(from, to, fraction)
                ))
            }
        }
        return result
    }

    public static func rotation(_ keys: [NIFKey<simd_quatf>], at time: Float) -> simd_quatf? {
        sample(keys, at: time) { simd_slerp($0, $1, $2) }
    }

    /// A bool key holds until the next key.
    public static func step(_ keys: [NIFKey<Bool>], at time: Float) -> Bool? {
        sample(keys, at: time) { from, to, fraction in fraction >= 1 ? to : from }
    }
}
