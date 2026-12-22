// Sync points: the flagged events of a clip, which a synced blender lines its children's
// phases up on (docs/skyrim/animation/behavior-clips.md#clip-synchronization).

import Foundation

/// The leader's place between two shared sync points.
nonisolated public struct BehaviorSyncAnchor: Equatable, Sendable {
    /// The shared sync point event IDs, in the first active child's order.
    public let ids: [Int]
    public let segment: Int
    /// 0 at the segment's first point, 1 at the next.
    public let fraction: Float
}

/// One clip's sync points: event ID and local time in its window, the first 8 in the clip's
/// own order, which is not always the order in time.
nonisolated struct BehaviorClipSyncPoints: Equatable {
    static let limit = 8

    let points: [(id: Int, time: Float)]
    let length: Float

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.length == rhs.length && lhs.points.map(\.id) == rhs.points.map(\.id)
            && lhs.points.map(\.time) == rhs.points.map(\.time)
    }

    init(points: [(id: Int, time: Float)], length: Float) {
        self.points = Array(points.prefix(Self.limit))
        self.length = length
    }

    /// The IDs every set holds, in the first set's order.
    static func shared(_ sets: [Self]) -> [Int] {
        guard let first = sets.first else { return [] }
        let others = sets.dropFirst().map { Set($0.points.map(\.id)) }
        return first.points.map(\.id).filter { id in others.allSatisfy { $0.contains(id) } }
    }

    private func times(of ids: [Int]) -> [Float]? {
        let times = ids.compactMap { id in points.first { $0.id == id }?.time }
        return times.count == ids.count && !ids.isEmpty ? times : nil
    }

    /// Where `time` lies among the shared points; the last segment wraps to the first.
    func anchor(at time: Float, ids: [Int]) -> BehaviorSyncAnchor? {
        guard length > 0, let times = times(of: ids) else { return nil }
        for segment in times.indices {
            let start = times[segment]
            var end = times[(segment + 1) % times.count]
            if end <= start { end += length }
            var local = time
            if local < start { local += length }
            if local >= start, local < end {
                return BehaviorSyncAnchor(
                    ids: ids, segment: segment, fraction: (local - start) / (end - start)
                )
            }
        }
        return nil
    }

    /// The local time at `anchor` in this clip, or nil when it lacks a shared point.
    func time(at anchor: BehaviorSyncAnchor) -> Float? {
        guard length > 0, let times = times(of: anchor.ids), times.indices.contains(anchor.segment)
        else { return nil }
        let start = times[anchor.segment]
        var end = times[(anchor.segment + 1) % times.count]
        if end <= start { end += length }
        let time = start + (end - start) * anchor.fraction
        return time >= length ? time - length : time
    }
}
