// Time-driven per-source gain ramps for WorldAudioEngine: the primitive a
// music crossfade is built from. Ramps advance from an explicit frame delta
// (never a wall clock), so they are deterministic, testable offline, and freeze
// with the world sim when the renderer pauses. Split from
// WorldAudioEngineSources.swift to stay inside the file-size limits.

import Foundation
import simd

/// A gain ramp on one source, advanced by explicit deltas in seconds.
nonisolated public struct GainFade: Equatable, Sendable {
    public enum Curve: Sendable {
        case amplitude
        /// A straight line in dB, as the game fades music.
        case decibels
    }

    /// Fade gain when the ramp started.
    let start: Float
    /// Fade gain the ramp is heading for, clamped to [0, 1].
    let target: Float
    /// Ramp length in seconds. Never negative; zero completes immediately.
    public let duration: Float
    /// Seconds advanced so far.
    public private(set) var elapsed: Float = 0
    /// Retire the source once the ramp completes (fade out and stop).
    public let stopsAtEnd: Bool
    let curve: Curve

    init(
        start: Float, target: Float, duration: Float, stopsAtEnd: Bool, curve: Curve = .amplitude
    ) {
        self.start = simd_clamp(start, 0, 1)
        self.target = simd_clamp(target, 0, 1)
        self.duration = max(duration, 0)
        self.stopsAtEnd = stopsAtEnd
        self.curve = curve
    }

    /// Completion tolerance in seconds. Advancing by a frame delta accumulates
    /// float error (60 additions of 1/60 do not sum to exactly 1), so a ramp
    /// that lands within a millisecond of its duration counts as done and snaps
    /// to the target — otherwise a fade-out could hover just above silence and
    /// never retire its source.
    static let completionEpsilon: Float = 1e-3

    public var isComplete: Bool {
        elapsed + Self.completionEpsilon >= duration
    }

    /// Fade gain at the current elapsed time; exactly `target` once complete.
    public var currentGain: Float {
        guard duration > 0, !isComplete else { return target }
        let progress = simd_clamp(elapsed / duration, 0, 1)
        switch curve {
        case .amplitude:
            return start + (target - start) * progress
        case .decibels:
            let from = Self.level(gain: start)
            return pow(10, (from + (Self.level(gain: target) - from) * progress) / 2000)
        }
    }

    /// Hundredths of a dB, from -10000 to 0.
    private static func level(gain: Float) -> Float {
        gain > 0 ? max(2000 * log10(gain), -10000) : -10000
    }

    /// Advances the ramp. A negative or zero delta is ignored, so a stalled or
    /// rewound clock can never run a fade backwards.
    public mutating func advance(by deltaTime: Float) {
        guard deltaTime > 0 else { return }
        elapsed = min(elapsed + deltaTime, duration)
    }
}

extension WorldAudioEngine {
    /// Ramps one source's fade gain to `target` over `overSeconds`.
    ///
    /// A second fade requested mid-ramp replaces the first, starting from the
    /// gain the source is at right now — the audible level never jumps. A
    /// duration of zero (or less) applies the target immediately. Returns false
    /// when no source carries that id.
    @discardableResult
    public func fadeSource(
        id: Int, to target: Float, overSeconds duration: Float, curve: GainFade.Curve = .amplitude
    ) -> Bool {
        startFade(id: id) { gain in
            GainFade(
                start: gain, target: target, duration: duration, stopsAtEnd: false, curve: curve
            )
        }
    }

    /// Ramps one source's fade gain to silence over `overSeconds` and stops it
    /// when the ramp completes, so a departing track retires itself. In dB, silence
    /// is the game's -40 dB. With a
    /// duration of zero the source stops on this call. Returns false when no
    /// source carries that id.
    @discardableResult
    public func fadeOutAndStopSource(
        id: Int, overSeconds duration: Float, curve: GainFade.Curve = .amplitude
    ) -> Bool {
        startFade(id: id) { gain in
            GainFade(
                start: gain, target: curve == .decibels ? MusicPlayRules.quietGain : 0,
                duration: duration, stopsAtEnd: true, curve: curve
            )
        }
    }

    /// True while a ramp is in flight on that source.
    func isFading(id: Int) -> Bool {
        sources.first { $0.id == id }?.activeFade != nil
    }

    /// Current fade multiplier of a source, or nil when there is no such
    /// source. 1 means "not faded".
    func fadeGain(of id: Int) -> Float? {
        sources.first { $0.id == id }?.fadeGain
    }

    /// Advances every in-flight ramp by one frame and applies the result.
    /// Sources whose fade-out completed are stopped here. Driven by
    /// `tick(listenerCell:deltaTime:)`, which the renderer only calls on
    /// unpaused frames — so a paused world freezes fades without a time jump on
    /// resume.
    /// `only` limits the step to those sources, as music in a paused world needs.
    public func advanceFades(deltaTime: Float, only: Set<Int>? = nil) {
        guard deltaTime > 0 else { return }
        var finished: [ActiveAudioSource] = []
        for source in sources where only?.contains(source.id) ?? true {
            guard var fade = source.activeFade else { continue }
            fade.advance(by: deltaTime)
            source.fadeGain = fade.currentGain
            if fade.isComplete {
                source.activeFade = nil
                if fade.stopsAtEnd {
                    finished.append(source)
                }
            } else {
                source.activeFade = fade
            }
            applyVolume(to: source)
        }
        for source in finished {
            stopSource(id: source.id)
        }
    }

    private func startFade(id: Int, _ makeFade: (_ gain: Float) -> GainFade) -> Bool {
        guard let source = sources.first(where: { $0.id == id }) else { return false }
        let fade = makeFade(source.fadeGain)
        source.fadeGain = fade.currentGain
        applyVolume(to: source)
        if fade.isComplete {
            source.activeFade = nil
            if fade.stopsAtEnd {
                stopSource(id: id)
            }
        } else {
            source.activeFade = fade
        }
        return true
    }
}
