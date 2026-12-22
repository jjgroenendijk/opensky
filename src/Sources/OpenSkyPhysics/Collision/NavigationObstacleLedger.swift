// The obstacle pieces that cut the navmesh now, each with a clock of its own
// (docs/skyrim/formats/navmesh.md#obstacle-references).

import OpenSkyFormatsESM

nonisolated public struct NavigationObstacleLedger: Sendable {
    /// One piece of one reference, by its place among that reference's pieces.
    private struct Slot: Hashable {
        let reference: FormID
        let ordinal: Int
    }

    private struct Cut {
        let piece: NavigationObstaclePiece
        let time: Double
    }

    /// Seconds this ledger has run.
    private var now: Double = 0
    private var cuts: [Slot: Cut] = [:]
    /// The pieces that move or can move, at the pose they were last cut with.
    public private(set) var moving: [NavigationObstaclePiece] = []
    /// The pieces of the bodies at rest.
    public private(set) var settled: [NavigationObstaclePiece] = []

    public init() {}

    public mutating func advance(by seconds: Float) {
        now += Double(max(seconds, 0))
    }

    /// Takes the poses of now. A piece that is new here or came to rest is cut with its new
    /// pose at once. A moving piece keeps the pose of its last cut until it moved far enough
    /// and its own second passed.
    /// - Returns: true when any piece has to be cut again.
    public mutating func update(
        moving posed: [NavigationObstaclePiece], settled resting: [NavigationObstaclePiece]
    ) -> Bool {
        var ordinals: [FormID: Int] = [:]
        var next: [Slot: Cut] = [:]
        next.reserveCapacity(posed.count)
        var pieces: [NavigationObstaclePiece] = []
        pieces.reserveCapacity(posed.count)
        var changed = posed.count != moving.count || resting != settled
        for piece in posed {
            let ordinal = ordinals[piece.reference, default: 0]
            ordinals[piece.reference] = ordinal + 1
            let slot = Slot(reference: piece.reference, ordinal: ordinal)
            let last = cuts[slot]
            let fresh = cutNow(piece, since: last)
            changed = changed || fresh != nil
            next[slot] = fresh ?? last
            pieces.append((fresh ?? last)?.piece ?? piece)
        }
        guard changed else { return false }
        (cuts, moving, settled) = (next, pieces, resting)
        return true
    }

    /// The new cut of `piece`, or nil when `last` still stands.
    private func cutNow(_ piece: NavigationObstaclePiece, since last: Cut?) -> Cut? {
        if let last {
            let waited = now - last.time >= Double(NavigationObstaclePiece.recutSeconds)
            guard waited, piece.needsRecut(since: last.piece) else { return nil }
        }
        return Cut(piece: piece, time: now)
    }
}
