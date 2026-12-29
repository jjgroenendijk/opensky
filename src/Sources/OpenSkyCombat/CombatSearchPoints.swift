// The places a combat group finds worth a look while it searches.
// See docs/skyrim/combat/search.md#search-points.

import simd

/// Where a search point came from, which decides how long it lasts.
nonisolated enum CombatSearchClue: Equatable, Sendable {
    /// A target of the group struck a member.
    case hit
    /// A member heard a target.
    case heard
    /// The last known place of a target. One that nobody ever saw is worth less.
    case lastKnown(wasSeen: Bool)
    /// A killer or an attacker stood there.
    case witnessed

    var seconds: Float {
        switch self {
        case .hit: 50
        case .heard, .witnessed, .lastKnown(wasSeen: true): 40
        case .lastKnown(wasSeen: false): 15
        }
    }
}

nonisolated struct CombatSearchPoint: Equatable, Sendable {
    /// Later points have a higher number.
    let id: Int
    let place: SIMD3<Float>
    var secondsLeft: Float
}

nonisolated struct CombatSearchPoints: Equatable, Sendable {
    /// Two points this near each other are one, with height counted for a quarter.
    static let mergeDistance: Float = 128
    static let heightShare: Float = 0.25
    /// One check clears every point this near the checked one.
    static let clearedDistance: Float = 256

    private(set) var points: [CombatSearchPoint] = []
    private(set) var newestID = 0

    var isEmpty: Bool {
        points.isEmpty
    }

    /// The point with the most time left comes first.
    var byUrgency: [CombatSearchPoint] {
        points.sorted { $0.secondsLeft > $1.secondsLeft }
    }

    /// Of two points that are the same, the one with more time left stays.
    mutating func add(_ clue: CombatSearchClue, at place: SIMD3<Float>) {
        let point = CombatSearchPoint(
            id: newestID + 1, place: place, secondsLeft: clue.seconds
        )
        guard let same = points.firstIndex(where: { Self.isSame($0.place, place) }) else {
            points.append(point)
            newestID = point.id
            return
        }
        if points[same].secondsLeft < point.secondsLeft {
            points[same] = point
            newestID = point.id
        }
    }

    mutating func advance(by seconds: Float) {
        points = points.compactMap { point in
            var point = point
            point.secondsLeft -= seconds
            return point.secondsLeft > 0 ? point : nil
        }
    }

    /// A member looked at `place`.
    mutating func check(_ place: SIMD3<Float>) {
        points.removeAll { simd_distance($0.place, place) <= Self.clearedDistance }
    }

    mutating func clear() {
        points = []
    }

    private static func isSame(_ one: SIMD3<Float>, _ other: SIMD3<Float>) -> Bool {
        var offset = one - other
        offset.z *= heightShare
        return simd_length(offset) < mergeDistance
    }
}
