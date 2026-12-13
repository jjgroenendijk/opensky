// Actor-local `.lip` evaluator. It steps the track on the render animation clock,
// maps the track's slots to TRI names and head angles, and writes them into the
// actor's FaceMorphPlayback and skeleton.

import Foundation
public import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
public import OpenSkyRenderCore
public import OpenSkyWorldInterface
import Synchronization

/// A skeleton whose head a lip track turns, on top of its clip and head tracking.
nonisolated public protocol LipHeadMotionApplying: AnyObject, Sendable {
    var speechHeadMotion: LipHeadMotion { get set }
}

nonisolated public struct LipSyncSnapshot: Equatable, Sendable {
    public static let empty = LipSyncSnapshot(
        activeLine: nil, trackTime: 0, unmappedActiveSlots: [], isHolding: false, head: .zero
    )

    public let activeLine: String?
    /// Seconds since the lip track went on the face, in frame time.
    public let trackTime: Double
    public let unmappedActiveSlots: [Int]
    /// True after the last frame, while it holds before the weights drop to 0.
    public let isHolding: Bool
    public let head: LipHeadMotion
}

nonisolated private struct LipSyncSession: Sendable {
    let track: LIPFile
    let binding: LipTargetBinding
    let line: String
    var startAnimationTime: Float
}

/// A cut line's face on its way back to rest.
nonisolated private struct LipSyncCut: Sendable {
    let weights: [String: Float]
    let head: LipHeadMotion
    let startAnimationTime: Float
}

/// Plays a line's lip track on the frame-time clock, as the game does: the track starts
/// at 0 when the line starts, each frame adds its frame time, and nothing reads the audio
/// back. See docs/engine/lip-sync.md#the-games-lip-clock.
nonisolated public final class LipSyncPlayback: RenderAnimation {
    nonisolated private struct State {
        var session: LipSyncSession?
        var cut: LipSyncCut?
        var lastWeights: [String: Float] = [:]
        var snapshot = LipSyncSnapshot.empty
        var isEnabled = true
    }

    /// The last frame holds this long past the track's end, then every weight drops to 0.
    static let endHold = 0.2
    /// A cut line's face blends back to rest over this long.
    static let cutBlend: Float = 0.75

    public let actor: FormID
    private let faceMorph: any LipMorphWeightApplying
    private let head: (any LipHeadMotionApplying)?
    private let state: Mutex<State>

    public var snapshot: LipSyncSnapshot {
        state.withLock { $0.snapshot }
    }

    public var isEnabled: Bool {
        get { state.withLock { $0.isEnabled } }
        set {
            state.withLock { $0.isEnabled = newValue }
            if !newValue {
                _ = faceMorph.clearLipWeights()
                head?.speechHeadMotion = .zero
            }
        }
    }

    /// `head` is the skeleton the head angles turn, or nil to drive the face only.
    public init(faceMorph: any LipMorphWeightApplying, head: (any LipHeadMotionApplying)? = nil) {
        actor = faceMorph.actor
        self.faceMorph = faceMorph
        self.head = head
        state = Mutex(State())
    }

    public func start(track: LIPFile, line: String, animationTime: Float) {
        let session = LipSyncSession(
            track: track,
            binding: LipCurveMapping.binding(
                slotsPerFrame: track.header.slotsPerFrame,
                availableTargets: faceMorph.targetNames
            ),
            line: line,
            startAnimationTime: animationTime
        )
        let snapshot = LipSyncSnapshot(
            activeLine: line, trackTime: 0, unmappedActiveSlots: [], isHolding: false, head: .zero
        )
        state.withLock {
            $0.session = session
            $0.cut = nil
            $0.snapshot = snapshot
        }
    }

    /// Puts the running track at `trackTime` at animation time `time`, so the mouth follows
    /// the voice's own clock (docs/engine/lip-sync.md#the-games-lip-clock).
    public func follow(trackTime: Float, at time: Float) {
        guard trackTime.isFinite, time.isFinite, trackTime >= 0 else { return }
        state.withLock { $0.session?.startAnimationTime = time - trackTime }
    }

    @discardableResult
    public func update(at time: Float) -> Int {
        let (isEnabled, session, cut) = state.withLock { ($0.isEnabled, $0.session, $0.cut) }
        guard isEnabled else { return 0 }
        guard let current = session else { return cut.map { blend($0, at: time) } ?? 0 }
        let trackTime = Double(max(0, time - current.startAnimationTime))
        let length = current.track.frameTrackLength
        guard trackTime < length + current.track.audioLead + Self.endHold else {
            return resetToBindPose()
        }
        let mapped = LipCurveMapping.map(
            current.track.frame(atTrackTime: trackTime), binding: current.binding
        )
        let snapshot = LipSyncSnapshot(
            activeLine: current.line,
            trackTime: trackTime,
            unmappedActiveSlots: mapped.unmappedActiveSlots,
            isHolding: trackTime >= length,
            head: mapped.head
        )
        state.withLock {
            $0.snapshot = snapshot
            $0.lastWeights = mapped.weights
        }
        head?.speechHeadMotion = mapped.head
        return faceMorph.setLipWeights(mapped.weights)
    }

    /// Cuts the line at `time`: the track goes, and the face blends back to rest over
    /// `cutBlend`. See docs/engine/lip-sync.md#what-stops-a-line.
    public func cut(at time: Float) {
        let started = state.withLock { state -> Bool in
            guard state.session != nil else { return false }
            state.cut = LipSyncCut(
                weights: state.lastWeights, head: state.snapshot.head, startAnimationTime: time
            )
            state.session = nil
            state.lastWeights = [:]
            state.snapshot = .empty
            return true
        }
        if started {
            update(at: time)
        }
    }

    private func blend(_ cut: LipSyncCut, at time: Float) -> Int {
        let share = 1 - min(max((time - cut.startAnimationTime) / Self.cutBlend, 0), 1)
        guard share > 0 else { return resetToBindPose() }
        head?.speechHeadMotion = cut.head.scaled(by: share)
        return faceMorph.setLipWeights(cut.weights.mapValues { $0 * share })
    }

    /// Cuts the line: every weight goes to 0 at once.
    @discardableResult
    public func resetToBindPose() -> Int {
        state.withLock {
            $0.session = nil
            $0.cut = nil
            $0.lastWeights = [:]
            $0.snapshot = .empty
        }
        head?.speechHeadMotion = .zero
        return faceMorph.clearLipWeights()
    }
}
