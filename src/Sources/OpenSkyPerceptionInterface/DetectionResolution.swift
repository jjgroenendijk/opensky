// What perception knows about pairs of actors, for conditions: a snapshot the
// main actor builds, like `ActorStateResolution`. A separate seam, because
// `GetDetected`, `GetLineOfSight`, and `GetDistance` are about pairs. Positions
// ride here, because only `GetDistance` needs them.
// See docs/skyrim/scripting/condition-functions.md and docs/skyrim/ai/detection.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
import simd

/// Where a reference stands, whether or not the perception pass follows it.
nonisolated public struct ReferenceStanding: Equatable, Sendable {
    public enum Space: Equatable, Sendable {
        case interior(FormID)
        /// The worldspace whose land it is, so a walled city and the land around it are one.
        case land(FormID)
    }

    public let position: SIMD3<Float>
    /// Nil for a deleted reference, which is nowhere.
    public let space: Space?
    /// An actor that no loaded cell holds sees and detects nothing.
    public let isUnloadedActor: Bool

    public init(position: SIMD3<Float>, space: Space?, isUnloadedActor: Bool = false) {
        self.position = position
        self.space = space
        self.isUnloadedActor = isUnloadedActor
    }
}

/// Resolved perception for a whole evaluation.
///
/// A value type over two dictionaries: cheap to build, cheap to copy, and
/// unable to go stale mid-evaluation the way a live read could.
nonisolated public struct DetectionResolution: Sendable {
    /// No perception at all, which is what a context with no world running
    /// carries. Every detection function is then a reason-tagged false and a
    /// tally bucket rather than a convincing zero.
    public static let empty = DetectionResolution()

    private let pairs: [DetectionPairKey: DetectionPairState]
    private let positions: [ReferenceKey: SIMD3<Float>]
    /// Where a reference stands that the pass does not follow. Only for main-actor reads.
    public var standings: (@MainActor @Sendable (ReferenceKey) -> ReferenceStanding?)?

    /// Whether an observer of the pass detects a target that is not loaded and stands at a
    /// place. Nil without a pass.
    public var detectsUnloaded: (@Sendable (DetectionPairKey, SIMD3<Float>) -> Bool)?

    public init(
        pairs: [DetectionPairKey: DetectionPairState] = [:],
        positions: [ReferenceKey: SIMD3<Float>] = [:]
    ) {
        self.pairs = pairs
        self.positions = positions
    }

    /// `observer`'s regard for `target`, or nil when the pass tracks no such
    /// pair.
    public func pair(observer: ReferenceKey, target: ReferenceKey) -> DetectionPairState? {
        pairs[DetectionPairKey(observer: observer, target: target)]
    }

    /// Distance between two references, or nil when the place of either is not known. Two
    /// references in different spaces are as far apart as a number can say
    /// (docs/skyrim/scripting/condition-functions-unloaded.md#where-the-actor-is).
    public func distance(from first: ReferenceKey, to second: ReferenceKey) -> Float? {
        if let start = positions[first], positions[second] != nil {
            return distance(from: start, to: second)
        }
        guard let start = standing(of: first), let end = standing(of: second) else { return nil }
        guard let space = start.space, space == end.space else { return .greatestFiniteMagnitude }
        let separation = simd_distance(
            positions[first] ?? start.position, positions[second] ?? end.position
        )
        return separation.isFinite ? separation : nil
    }

    /// Whether `actor` is outside the loaded cells, where it sees and detects nothing.
    func isUnloadedActor(_ actor: ReferenceKey) -> Bool {
        standing(of: actor)?.isUnloadedActor == true
    }

    /// Whether `observer` detects an unloaded `target`; nil when the target is loaded or
    /// its place is not known
    /// (docs/skyrim/scripting/condition-functions-unloaded.md#detecting-an-unloaded-actor).
    func detection(ofUnloaded target: ReferenceKey, by observer: ReferenceKey) -> Bool? {
        guard
            let detectsUnloaded, let end = standing(of: target), end.isUnloadedActor,
            let start = standing(of: observer)
        else { return nil }
        guard let space = end.space, space == start.space else { return false }
        return detectsUnloaded(
            DetectionPairKey(observer: observer, target: target), end.position
        )
    }

    private func standing(of key: ReferenceKey) -> ReferenceStanding? {
        guard let standings else { return nil }
        return MainActor.assumeIsolated { standings(key) }
    }

    func distance(from start: SIMD3<Float>, to second: ReferenceKey) -> Float? {
        guard let end = positions[second] else { return nil }
        let separation = simd_distance(start, end)
        return separation.isFinite ? separation : nil
    }

    var isEmpty: Bool {
        pairs.isEmpty && positions.isEmpty
    }

    /// Pairs this resolution knows about.
    var pairCount: Int {
        pairs.count
    }
}

nonisolated extension DetectionResolution: ConditionResolution {}

nonisolated extension ConditionContext {
    /// The one seam the perception pass comes through, shaped
    /// exactly like the four above. Empty in a context with no world running,
    /// which makes every detection function a reason-tagged false rather than a
    /// convincing "not detected".
    public var detection: DetectionResolution {
        _read { yield self[resolution: DetectionResolution.self] }
        set {
            self[resolution: DetectionResolution.self] = newValue
        }
    }
}
