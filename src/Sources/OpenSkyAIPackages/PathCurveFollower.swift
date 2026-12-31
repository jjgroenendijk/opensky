// How a walker steers along the curve of its path: the nearest point, searched forward only, a
// target ahead of it, and a blend of two directions. See
// docs/skyrim/ai/following-a-path.md#steering-along-the-curve.

import OpenSkyWorldInterface
import simd

nonisolated struct PathCurveFollower: Equatable, Sendable {
    /// The straight parts that stand for one stretch.
    static let chords = 10
    /// Below this distance from its target the walker follows the curve's direction alone.
    static let onCurve: Float = 0.1
    /// Up to this distance from the curve the walker aims at the nearest point itself.
    static let nearCurve: Float = 1
    /// From this distance on, the search goes on to the next stretch.
    static let searchOnDistance: Float = 10
    /// How far along the curve the fallback chord reaches.
    static let chordLength: Float = 10
    /// The height counts in the distance to a point further above or below than this.
    static let heightReach: Float = 180

    /// Where the walker got the path, then its points, so stretch n ends at waypoint n.
    let stretches: [PathCubic]
    /// The ends of all chords, `chords` for each stretch, after the first point.
    private let samples: [SIMD3<Float>]
    /// The walker's radius, R in the share e / 2R.
    let radius: Float

    /// The chord that holds the nearest point, and the nearest point's share along it. They
    /// never move back.
    private var chord = 0
    private var share: Float = 0
    private var isFirstSearch = true
    /// The walker's distance from the nearest point.
    private(set) var distance: Float = 0

    init(start: SIMD3<Float>, path: NavigationPath, radius: Float) {
        self.radius = max(radius, 1)
        let points = [start] + path.waypoints
        let hasSlopes = path.slopes.count == path.waypoints.count - 1
        stretches = zip(points, points.dropFirst()).enumerated().map { index, ends in
            let slope = hasSlopes && index > 0
                ? path.slopes[index - 1] : NavigationPathSlope(start: .zero, end: .zero)
            return PathCubic(
                from: (ends.0, slope.start), to: (ends.1, slope.end),
                hasStraightSlope: slope.start.z == 0 && slope.end.z == 0
            )
        }
        samples = [start] + stretches.flatMap { cubic in
            (1 ... Self.chords).map {
                $0 == Self.chords ? cubic.end : cubic.point(at: Float($0) / Float(Self.chords))
            }
        }
    }

    /// The stretch that holds the nearest point; it ends at the waypoint of the same number.
    var stretch: Int {
        min(chord / Self.chords, max(stretches.count - 1, 0))
    }

    /// The nearest point is the end of its stretch.
    var isAtStretchEnd: Bool {
        chord % Self.chords == Self.chords - 1 && share >= 1
    }

    /// The nearest point is the waypoint `index` or lies past it.
    func hasPassed(_ index: Int) -> Bool {
        stretch > index || stretch == index && isAtStretchEnd
    }

    // MARK: The nearest point

    /// Moves the place to the point nearest to `feet`, between the waypoint before `first` and
    /// the waypoint `last`. The height always counts for a swimmer.
    mutating func follow(
        _ feet: SIMD3<Float>, countsHeight: Bool = false, from first: Int = 0,
        through last: Int = .max
    ) {
        let last = min(last, stretches.count - 1)
        guard last >= 0 else { return }
        if stretch < first, first <= last {
            (chord, share) = (first * Self.chords, 0)
        }
        let isSolid = countsHeight || isFirstSearch
        isFirstSearch = false
        var best = nearest(on: stretch, to: feet, isSolid: isSolid)
        var next = stretch + 1
        while
            next <= last,
            best.distance >= Self.searchOnDistance || best.place == (next * Self.chords - 1, 1)
        {
            let candidate = nearest(on: next, to: feet, isSolid: isSolid)
            if candidate.distance <= best.distance {
                best = candidate
            }
            next += 1
        }
        (chord, share) = best.place
        distance = best.distance
    }

    private func nearest(
        on stretch: Int, to feet: SIMD3<Float>, isSolid: Bool
    ) -> (place: (chord: Int, share: Float), distance: Float) {
        let start = stretch * Self.chords
        var best = (place: (chord: start, share: Float(0)), distance: Float.infinity)
        for index in max(start, chord) ..< start + Self.chords {
            let point = PathChordPoint(
                on: (samples[index], samples[index + 1]), from: index == chord ? share : 0,
                nearest: feet, isSolid: isSolid
            )
            if point.distance <= best.distance {
                best = ((index, point.share), point.distance)
            }
        }
        return best
    }

    private func point(_ place: (chord: Int, share: Float)) -> SIMD3<Float> {
        guard samples.indices.contains(place.chord + 1) else { return samples[samples.count - 1] }
        return simd_mix(
            samples[place.chord], samples[place.chord + 1], SIMD3(repeating: place.share)
        )
    }

    // MARK: Steering

    /// The unit direction to walk in from `feet`; zero on a path without a length.
    func steer(from feet: SIMD3<Float>) -> SIMD2<Float> {
        let nearest = point((chord, share))
        let away = Self.flat(feet - nearest)
        let target = away <= Self.nearCurve ? (chord, share) : place(away, from: (chord, share))
        let toTarget = point(target) - feet
        let left = Self.flat(toTarget)
        guard left > Self.onCurve else { return direction(at: target) }
        let aim = Self.unit(toTarget)
        var way = direction(at: target)
        if simd_dot(way, aim) < 0 {
            way = chordDirection(at: target)
        }
        let share = simd_clamp(left / (2 * radius), 0, 1)
        return Self.unit(SIMD3(aim * share + way * (1 - share), 0))
    }

    /// The direction of the curve at the nearest point.
    var pathDirection: SIMD2<Float> {
        direction(at: (chord, share))
    }

    private func direction(at place: (chord: Int, share: Float)) -> SIMD2<Float> {
        guard samples.count > 1 else { return .zero }
        let chord = min(place.chord, samples.count - 2)
        let time = (Float(chord % Self.chords) + (chord == place.chord ? place.share : 1))
            / Float(Self.chords)
        let slope = stretches[chord / Self.chords].slope(at: time)
        guard Self.flat(slope) > PathCubic.leastSlope else { return chordDirection(at: place) }
        return Self.unit(slope)
    }

    /// The direction from `place` to a point a little further on, or of the end of the curve.
    private func chordDirection(at place: (chord: Int, share: Float)) -> SIMD2<Float> {
        let start = point(place)
        let ahead = self.place(Self.chordLength, from: place)
        if ahead.chord < samples.count - 1 {
            return Self.unit(point(ahead) - start)
        }
        let end = samples[samples.count - 1]
        let before = samples.last { Self.flat($0 - end) >= Self.chordLength } ?? samples[0]
        return Self.unit(end - before)
    }

    /// The first place after `start` that lies `length` from it in a straight line, seen from
    /// above, or the end of the curve.
    private func place(
        _ length: Float, from start: (chord: Int, share: Float)
    ) -> (chord: Int, share: Float) {
        let origin = point(start)
        for index in start.chord ..< max(samples.count - 1, start.chord)
            where Self.flat(samples[index + 1] - origin) >= length
        {
            let from = samples[index] - origin
            let line = samples[index + 1] - samples[index]
            let square = simd_length_squared(SIMD2(line.x, line.y))
            let along = simd_dot(SIMD2(from.x, from.y), SIMD2(line.x, line.y))
            let inside = max(length * length - simd_length_squared(SIMD2(from.x, from.y)), 0)
            guard square > 0 else { continue }
            let share = ((along * along + square * inside).squareRoot() - along) / square
            return (index, simd_clamp(share, 0, 1))
        }
        return (samples.count - 1, 0)
    }

    // MARK: Places on the path

    /// The place on the path as a number: that of the point behind it, with the walker's start
    /// as 0, plus the share of the way to the next point.
    var progress: Float {
        number(of: (chord, share))
    }

    /// The number of the place where the path comes within `radius` of waypoint `end`.
    func progress(within radius: Float, of end: Int) -> Float {
        let last = min((end + 1) * Self.chords, samples.count - 1)
        for index in stride(from: last - 1, through: 0, by: -1) {
            let from = samples[index] - samples[last], line = samples[index + 1] - samples[index]
            let away = simd_length_squared(SIMD2(from.x, from.y)) - radius * radius
            guard away > 0 else { continue }
            let square = simd_length_squared(SIMD2(line.x, line.y))
            guard square > 0 else { return number(of: (index, 1)) }
            let along = simd_dot(SIMD2(from.x, from.y), SIMD2(line.x, line.y))
            let root = max(along * along - square * away, 0).squareRoot()
            return number(of: (index, simd_clamp((-along - root) / square, 0, 1)))
        }
        return 0
    }

    private func number(of place: (chord: Int, share: Float)) -> Float {
        guard samples.count > 1 else { return 0 }
        let chord = min(place.chord, samples.count - 2)
        let first = chord / Self.chords * Self.chords
        let lengths = (first ..< first + Self.chords).map {
            simd_distance(samples[$0], samples[$0 + 1])
        }
        let whole = lengths.reduce(0, +)
        let done = lengths.prefix(chord - first).reduce(0, +) + lengths[chord - first]
            * (chord == place.chord ? place.share : 1)
        return Float(first / Self.chords) + (whole > 0 ? done / whole : 1)
    }

    /// The nearest point and the ends of the chords up to waypoint `end`, seen from above.
    func points(through end: Int) -> [SIMD2<Float>] {
        let last = min((end + 1) * Self.chords, samples.count - 1)
        let ahead = chord + 1 <= last ? Array(samples[(chord + 1) ... last]) : []
        return ([point((chord, share))] + ahead).map { SIMD2($0.x, $0.y) }
    }

    /// The place `length` further along the curve, and the curve's direction there.
    func place(after length: Float) -> (point: SIMD3<Float>, direction: SIMD2<Float>) {
        var left = length
        var from = point((chord, share))
        for index in chord ..< max(samples.count - 1, chord) {
            let step = simd_distance(from, samples[index + 1])
            if left < step {
                let done = index == chord ? share : 0
                let place = (index, done + (1 - done) * left / step)
                return (point(place), direction(at: place))
            }
            left -= step
            from = samples[index + 1]
        }
        return (from, direction(at: (samples.count - 1, 0)))
    }

    /// The curve's direction where it arrives at waypoint `end`.
    func direction(at end: Int) -> SIMD2<Float> {
        direction(at: ((end + 1) * Self.chords - 1, 1))
    }

    // MARK: Lengths

    /// The length of the curve from the nearest point to waypoint `end`; nil past it.
    func remaining(to end: Int) -> Float? {
        guard stretch <= end, end < stretches.count else { return nil }
        let last = (end + 1) * Self.chords
        let here = simd_distance(point((chord, share)), samples[chord + 1])
        return (chord + 1 ..< last).reduce(here) {
            $0 + simd_distance(samples[$1], samples[$1 + 1])
        }
    }

    /// The place `length` further along the curve, for a walker that nothing holds.
    func point(after length: Float) -> SIMD3<Float> {
        place(after: length).point
    }

    /// The bends ahead within `reach`, each with its radius and its distance along the curve.
    func bends(within reach: Float) -> [(radius: Float, distance: Float)] {
        var bends: [(radius: Float, distance: Float)] = []
        var walked: Float = 0
        var from = point((chord, share))
        for index in chord ..< max(samples.count - 1, chord) {
            let time = Float(index % Self.chords) + (index == chord ? share : 0)
            bends.append((
                stretches[index / Self.chords].bendRadius(at: time / Float(Self.chords)), walked
            ))
            walked += simd_distance(from, samples[index + 1])
            from = samples[index + 1]
            guard walked <= reach else { break }
        }
        return bends
    }

    private static func flat(_ vector: SIMD3<Float>) -> Float {
        simd_length(SIMD2(vector.x, vector.y))
    }

    private static func unit(_ vector: SIMD3<Float>) -> SIMD2<Float> {
        let length = flat(vector)
        return length > 0 ? SIMD2(vector.x, vector.y) / length : .zero
    }
}

/// The point of one chord nearest to a walker.
nonisolated private struct PathChordPoint {
    let share: Float
    let distance: Float

    /// Searches `chord` from the share `first` on.
    init(
        on chord: (start: SIMD3<Float>, end: SIMD3<Float>), from first: Float,
        nearest feet: SIMD3<Float>, isSolid: Bool
    ) {
        func nearest(_ axes: SIMD3<Float>) -> (share: Float, away: SIMD3<Float>) {
            let span = chord.end - chord.start
            let flat = span * axes
            let square = simd_length_squared(flat)
            let share = square > 0
                ? min(max(simd_dot((feet - chord.start) * axes, flat) / square, first), 1) : 1
            return (share, feet - chord.start - span * share)
        }
        let flat = nearest(SIMD3(1, 1, 0))
        if isSolid || abs(flat.away.z) > PathCurveFollower.heightReach {
            let solid = nearest(SIMD3(1, 1, 1))
            (share, distance) = (solid.share, simd_length(solid.away))
        } else {
            (share, distance) = (flat.share, simd_length(SIMD2(flat.away.x, flat.away.y)))
        }
    }
}
