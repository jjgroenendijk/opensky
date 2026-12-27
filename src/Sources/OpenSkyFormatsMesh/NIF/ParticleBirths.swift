// How many particles an emitter controller gives in one update. Rules:
// docs/skyrim/rendering/particle-motion.md#birth-rate.

import Foundation
import simd

/// The part of a birth that one update leaves for the next.
nonisolated public struct ParticleBirthCarry: Equatable, Sendable {
    var births: Float = 0
    var density: Float = 0

    public init() {}
}

/// One update of a controller, from `start` to `end` in seconds of playback.
nonisolated public struct ParticleBirthStep: Sendable {
    /// The most births of each span of time that the emitter is on.
    static let spanLimit = 15
    static let mostSpans = 20
    /// The game's limit counts frames of its own rate. A longer step stands for several.
    static let framesPerSecond: Float = 60

    let start: Float
    let end: Float
    /// The emit scale of the distance now, and one update before.
    public let scale: Float
    let scaleBefore: Float

    public init(start: Float, end: Float, scale: Float, scaleBefore: Float) {
        self.start = start
        self.end = end
        self.scale = scale
        self.scaleBefore = scaleBefore
    }

    fileprivate var limit: Int {
        Self.spanLimit * max(Int(((end - start) * Self.framesPerSecond).rounded()), 1)
    }
}

nonisolated extension ParticleEmitterController {
    /// The births of `step`, times `density`, the share the particle budget leaves.
    public func births(
        in step: ParticleBirthStep, density: Float, carry: inout ParticleBirthCarry
    ) -> Int {
        guard let rate = keyedRate(at: (step.start + step.end) / 2) else { return 0 }
        var births = 0
        for part in onParts(from: step.start, to: step.end).prefix(ParticleBirthStep.mostSpans) {
            births += count(of: part, rate: rate, step: step, carry: &carry)
        }
        guard density < 1 else { return births }
        carry.density += Float(births) * max(density, 0)
        let kept = carry.density.rounded(.down)
        carry.density -= kept
        return Int(kept)
    }

    private func count(
        of part: OnPart, rate: Float, step: ParticleBirthStep, carry: inout ParticleBirthCarry
    ) -> Int {
        let now = rate * step.scale * (part.end - part.spanStart)
        let before = rate * step.scaleBefore * max(part.start - part.spanStart, 0)
        let exact = max(now - before, 0)
        guard exact.isFinite else { return 0 }
        var births = exact.rounded(.down)
        carry.births += exact - births
        if carry.births >= 1 {
            carry.births -= 1
            births += step.scale > 0 && step.scaleBefore > 0 ? 1 : 0
        }
        return Int(min(births, Float(step.limit)))
    }

    /// The part of an "on" span that lies in an update, in the controller's own time.
    private struct OnPart {
        let spanStart: Float
        let start: Float
        let end: Float
    }

    private func onParts(from first: Float, to last: Float) -> [OnPart] {
        windows(from: first, to: last).flatMap { window in
            spans.compactMap { span in
                let start = max(window.lowerBound, span.start)
                let end = min(window.upperBound, span.end)
                return end > start ? OnPart(spanStart: span.start, start: start, end: end) : nil
            }
        }
    }

    /// The stretches of controller time an update covers: two when it crosses a loop's end.
    private func windows(from first: Float, to last: Float) -> [ClosedRange<Float>] {
        let start = timing.controllerTime(at: first)
        let end = timing.controllerTime(at: last)
        let covered = (last - first) * timing.frequency
        let length = timing.stopTime - timing.startTime
        guard timing.cycle == .loop, length > 0, covered > 0 else {
            return [min(start, end) ... max(start, end)]
        }
        guard end < start || covered >= length else { return [start ... end] }
        let whole = max(Int((covered - (timing.stopTime - start)) / length), 0)
        let loop = timing.startTime ... timing.stopTime
        return [start ... max(timing.stopTime, start)]
            + Array(repeating: loop, count: min(whole, ParticleBirthStep.mostSpans))
            + [timing.startTime ... max(end, timing.startTime)]
    }

    /// When the emitter is on, in controller time. An even track starts with the rate keys.
    private var spans: [(start: Float, end: Float)] {
        guard active.count > 1 else {
            guard active.first?.value ?? true else { return [] }
            return [(birthRate.count > 1 ? birthRate[0].time : 0, .infinity)]
        }
        var spans: [(start: Float, end: Float)] = []
        var began: Float? = active[0].value ? -Float.infinity : nil
        for key in active {
            if key.value, began == nil {
                began = key.time
            } else if !key.value, let start = began {
                spans.append((start, key.time))
                began = nil
            }
        }
        if let began {
            spans.append((began, .infinity))
        }
        return spans.map { (max($0.start, min(active[0].time, timing.startTime)), $0.end) }
    }
}
