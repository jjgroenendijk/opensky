// Clip travel read from `hkaDefaultAnimatedReferenceFrame`: samples spread evenly
// over the clip, each a position and a heading about `m_up`
// (docs/skyrim/formats/hka-animation.md).

import Foundation
import OpenSkyFormatsAnimation
import simd

nonisolated extension HKADefaultAnimatedReferenceFrame {
    /// The frame at `time` seconds, linear between the two nearest samples.
    func pose(at time: Float) -> HKABonePose? {
        guard let first = samples.first else { return nil }
        var sample = first
        if samples.count > 1, duration > 0 {
            let position = min(max(time / duration, 0), 1) * Float(samples.count - 1)
            let low = min(Int(position), samples.count - 2)
            let amount = position - Float(low)
            sample = samples[low] + (samples[low + 1] - samples[low]) * amount
        }
        let axis = SIMD3(up.x, up.y, up.z)
        let length = simd_length(axis)
        return HKABonePose(
            translation: SIMD3(sample.x, sample.y, sample.z),
            rotation: length > 0
                ? simd_quatf(angle: sample.w, axis: axis / length)
                : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3(repeating: 1)
        )
    }

    /// The travel from `start` to `end`. A looped clip travels to the window edge, over the
    /// full window for each extra loop, and on from the other edge. `loops` is below 0
    /// when the clip plays backwards.
    func motion(
        from start: Float, to end: Float, loops: Int, window: ClosedRange<Float>
    ) -> BehaviorRootMotion {
        let (leaves, enters) = loops < 0
            ? (window.lowerBound, window.upperBound) : (window.upperBound, window.lowerBound)
        guard
            let from = pose(at: start), let to = pose(at: end),
            let exit = pose(at: leaves), let entry = pose(at: enters)
        else { return .identity }
        guard loops != 0 else {
            return BehaviorPoseMath.rootMotion(from: from, to: to, isExtracted: true)
        }
        var travel = BehaviorPoseMath.rootMotion(from: from, to: exit, isExtracted: true)
        let round = BehaviorPoseMath.rootMotion(from: entry, to: exit, isExtracted: true)
        for _ in 1 ..< max(abs(loops), 1) {
            travel = BehaviorPoseMath.concatenating(travel, round)
        }
        return BehaviorPoseMath.concatenating(
            travel, BehaviorPoseMath.rootMotion(from: entry, to: to, isExtracted: true)
        )
    }
}
