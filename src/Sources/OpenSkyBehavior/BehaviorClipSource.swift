// The seam between `hkbClipGenerator` and a loaded animation. The engine answer
// samples `HKASplineCompressedAnimation` through `hkaAnimationBinding`; the test
// answer is a clip built in code, so the evaluator runs without a packfile.

import Foundation
public import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyGameData

/// One loadable animation, as the evaluator needs it: how long it runs and what
/// the bones look like at a time inside it.
nonisolated public protocol BehaviorClip {
    /// Clip length in seconds. Zero or less means the clip cannot be sampled,
    /// and a clip generator holding one produces the reference pose.
    var duration: Float { get }
    /// Local bone samples at `time` seconds from clip start, clamped into the
    /// clip by the implementation. Never throws: a sampling failure comes back
    /// as an empty sample list, which leaves every bone at the reference pose.
    func samples(at time: Float) -> [HKABoneTransformSample]
    /// Sampled frames in the clip; 0 when unknown.
    var frameCount: Int { get }
    /// The clip's travel path. A clip without one animates in place, however far its root
    /// bone moves.
    var referenceFrame: HKADefaultAnimatedReferenceFrame? { get }
    /// The clip's own annotations, earliest first, in seconds from clip start.
    /// Each one names an event the evaluator raises as playback passes it —
    /// which is where Skyrim's `FootLeft` and `FootRight` come from, so a clip
    /// that drops these is silent underfoot (see HKAAnnotationTrack.swift).
    var annotations: [HKAAnnotation] { get }
    /// True when the samples are changes to add to a pose (`m_blendHint`).
    var isAdditive: Bool { get }
    /// The name of each transform track, in track order, where the clip names them.
    /// A paired clip names its tracks after the bones of both actors.
    var trackNames: [String?] { get }
}

nonisolated extension BehaviorClip {
    public var referenceFrame: HKADefaultAnimatedReferenceFrame? {
        nil
    }

    public var frameCount: Int {
        0
    }

    /// Unannotated unless the clip says otherwise, so a test clip built in code
    /// stays a bone source and nothing else.
    public var annotations: [HKAAnnotation] {
        []
    }

    public var isAdditive: Bool {
        false
    }

    public var trackNames: [String?] {
        []
    }
}

/// Where a clip generator's animation comes from. One instance is shared by
/// every clip generator of one graph instance.
nonisolated public protocol BehaviorClipSource {
    /// The clip a generator names, or nil when this source cannot supply it.
    /// Both spellings are passed because vanilla data uses both: most
    /// generators carry a name, and a few carry only a binding index.
    func clip(named name: String?, bindingIndex: Int) -> (any BehaviorClip)?
    /// The same clip, read on the caller's thread when it is not loaded, for a rule that must
    /// answer before the clip plays (docs/opensky/decisions/concurrency.md).
    func clipNow(named name: String?, bindingIndex: Int) -> (any BehaviorClip)?
    /// True while the clip is being read off the main actor, so nil means "not yet".
    func isLoading(named name: String?, bindingIndex: Int) -> Bool
    /// The same clip, kept loaded for as long as the caller keeps the answer. `priority` marks
    /// a clip that nothing plays yet, which loads after the ones that play.
    func hold(named name: String?, bindingIndex: Int, priority: AssetLoadPriority)
        -> BehaviorClipHold
}

nonisolated extension BehaviorClipSource {
    public func clipNow(named name: String?, bindingIndex: Int) -> (any BehaviorClip)? {
        clip(named: name, bindingIndex: bindingIndex)
    }

    /// A source that answers at once never has a clip in flight.
    public func isLoading(named _: String?, bindingIndex _: Int) -> Bool {
        false
    }

    /// A source that keeps every clip has nothing to release.
    public func hold(
        named name: String?,
        bindingIndex: Int,
        priority _: AssetLoadPriority
    ) -> BehaviorClipHold {
        if let clip = clip(named: name, bindingIndex: bindingIndex) {
            return BehaviorClipHold(.loaded(clip))
        }
        let isLoading = isLoading(named: name, bindingIndex: bindingIndex)
        return BehaviorClipHold(isLoading ? .loading : .missing)
    }
}

/// A source that supplies nothing. The evaluator stays usable — every clip
/// generator falls back to the reference pose and costs one tally entry — which
/// is what the graph-shape unit tests and the structural half of the real-data
/// probe want.
nonisolated public struct EmptyBehaviorClipSource: BehaviorClipSource, Sendable {
    public func clip(named _: String?, bindingIndex _: Int) -> (any BehaviorClip)? {
        nil
    }

    public init() {}
}

/// A clip backed by a decoded spline animation and its binding: the adapter
/// over the sampling seam that already existed before this milestone.
nonisolated public struct SplineBehaviorClip: BehaviorClip, Sendable {
    public let animation: HKASplineCompressedAnimation
    public let binding: HKAAnimationBinding
    public let referenceFrame: HKADefaultAnimatedReferenceFrame?

    public init(
        animation: HKASplineCompressedAnimation,
        binding: HKAAnimationBinding,
        referenceFrame: HKADefaultAnimatedReferenceFrame? = nil
    ) {
        self.animation = animation
        self.binding = binding
        self.referenceFrame = referenceFrame
    }

    public var duration: Float {
        animation.duration
    }

    public var frameCount: Int {
        animation.frameCount
    }

    public var annotations: [HKAAnnotation] {
        animation.annotations
    }

    public var isAdditive: Bool {
        binding.isAdditive
    }

    /// Havok exports one annotation track per transform track, named after its bone.
    public var trackNames: [String?] {
        animation.annotationTracks.map(\.name)
    }

    public func samples(at time: Float) -> [HKABoneTransformSample] {
        guard animation.duration > 0, time.isFinite else { return [] }
        let clamped = min(max(time, 0), animation.duration)
        return attempt { try animation.boneLocalTransforms(at: clamped, binding: binding) } ?? []
    }
}

/// A source backed by an in-memory table, keyed by the generator's animation name and by
/// binding index. A caller that already resolved its clips hands one to the instance.
nonisolated public struct BehaviorClipTable: BehaviorClipSource {
    private let byName: [String: any BehaviorClip]
    private let byIndex: [Int: any BehaviorClip]

    public init(
        byName: [String: any BehaviorClip] = [:],
        byIndex: [Int: any BehaviorClip] = [:]
    ) {
        self.byName = byName
        self.byIndex = byIndex
    }

    /// Name lookup wins over index lookup, because a name survives a character
    /// file whose animation list a mod reordered.
    public func clip(named name: String?, bindingIndex: Int) -> (any BehaviorClip)? {
        if let name, let clip = byName[Self.key(name)] {
            return clip
        }
        return byIndex[bindingIndex]
    }

    /// Animation names are compared case-insensitively on normalized
    /// separators, because Bethesda's authored names and the archive paths that
    /// carry them disagree on both.
    public static func key(_ name: String) -> String {
        name.replacingOccurrences(of: "/", with: "\\").lowercased()
    }
}
