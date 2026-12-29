// The places around one target: the arcs its fighters booked, so two of them do not
// stand in one place. See docs/skyrim/combat/movement.md#places-around-the-target.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM

nonisolated struct CombatPlaceBook: Equatable, Sendable {
    /// One booked arc, by its centre bearing from the target and half its width, in radians.
    struct Arc: Equatable, Sendable {
        var centre: Float
        var halfWidth: Float

        /// How far `bearing` lies off the centre.
        func offset(of bearing: Float) -> Float {
            abs(CombatPlaceBook.turn(bearing - centre))
        }

        func overlaps(_ other: Arc) -> Bool {
            offset(of: other.centre) < halfWidth + other.halfWidth
        }
    }

    private(set) var arcs: [ReferenceKey: Arc] = [:]

    /// Books `arc` for `owner` in place of its old one. False when it does not fit.
    @discardableResult
    mutating func book(_ arc: Arc, for owner: ReferenceKey) -> Bool {
        guard arcs.allSatisfy({ $0.key == owner || !$0.value.overlaps(arc) })
        else { return false }
        arcs[owner] = arc
        return true
    }

    mutating func free(_ owner: ReferenceKey) {
        arcs[owner] = nil
    }

    /// Frees the arcs of every fighter `keeps` rejects.
    mutating func keep(where keeps: (ReferenceKey) -> Bool) {
        arcs = arcs.filter { keeps($0.key) }
    }

    /// An angle in -pi...pi.
    static func turn(_ angle: Float) -> Float {
        remainder(angle, 2 * .pi)
    }
}

/// The body that books a place: half its larger side-to-side size, scaled.
nonisolated struct CombatPlaceBody: Equatable, Sendable {
    static let leastRadius: Float = 16
    static let leastWidth: Float = 32
    static let radiusFactor: Float = 2 * 1.25
    static let widthFactor: Float = 2
    static let widthLimits: ClosedRange<Float> = 10 * .pi / 180 ... .pi

    var radius: Float
    var width: Float

    init(halfSide: Float) {
        let half = halfSide.isFinite ? max(halfSide, 0) : 0
        radius = max(half, Self.leastRadius)
        width = max(2 * half, Self.leastWidth)
    }

    /// Half the arc the body takes at `distance` from its target.
    func halfWidth(at distance: Float) -> Float {
        let arc = max(Self.radiusFactor * radius, Self.widthFactor * width) / max(distance, 1)
        return min(max(arc, Self.widthLimits.lowerBound), Self.widthLimits.upperBound) / 2
    }
}

/// What the movement loop reads about the places round its target this step.
nonisolated struct CombatPlaceInputs: Equatable, Sendable {
    typealias Arc = CombatPlaceBook.Arc

    /// The bearings a free place is looked for at, all round the compass.
    static let bearingCount = 24
    /// A fighter is out of position past this share of its arc's half width.
    static let holdShare: Float = 0.67
    /// A place within this angle of the fighter's old arc counts as nearer.
    static let oldArcAngle: Float = 60 * .pi / 180
    static let oldArcShare: Float = 0.75
    /// With the target further away than this, no place is booked.
    static let greatestDistance: Float = 2048
    /// A wall may move a place in to this share of its distance.
    static let wallShare: Float = 0.67

    /// The fighter's own arc, and those of the others.
    var own: Arc?
    var others: [Arc] = []
    var body = CombatPlaceBody(halfSide: 0)

    /// The arc of a place on `bearing`, `distance` from the target; nil when it is taken.
    func freeArc(at bearing: Float, distance: Float) -> Arc? {
        let arc = Arc(centre: bearing, halfWidth: body.halfWidth(at: distance))
        return others.contains { $0.overlaps(arc) } ? nil : arc
    }

    /// Whether `bearing` lies in the fighter's own arc, up to `share` of its half width.
    func holds(_ bearing: Float, share: Float) -> Bool {
        own.map { $0.offset(of: bearing) <= share * $0.halfWidth } ?? false
    }

    func isOutOfPosition(_ bearing: Float) -> Bool {
        !holds(bearing, share: Self.holdShare)
    }

    /// The free places `distance` from the target, nearest to the fighter first. The fighter
    /// stands on `bearing`, `away` from the target.
    func places(from bearing: Float, away: Float, distance: Float) -> [Arc] {
        let step = 2 * Float.pi / Float(Self.bearingCount)
        var found: [(arc: Arc, way: Float)] = []
        for index in 0 ..< Self.bearingCount {
            let centre = CombatPlaceBook.turn(Float(index) * step)
            guard let arc = freeArc(at: centre, distance: distance) else { continue }
            let turn = cosf(CombatPlaceBook.turn(centre - bearing))
            let square = away * away + distance * distance - 2 * away * distance * turn
            var way = max(square, 0).squareRoot()
            if let own, own.offset(of: centre) <= Self.oldArcAngle {
                way *= Self.oldArcShare
            }
            found.append((arc, way))
        }
        return found.sorted { ($0.way, $0.arc.centre) < ($1.way, $1.arc.centre) }.map(\.arc)
    }

    /// The arc a fighter on `bearing` books for a place it was given: one round its own
    /// bearing when that lies well inside the place.
    func booked(_ place: Arc, standingOn bearing: Float) -> Arc {
        place.offset(of: bearing) <= Self.holdShare * place.halfWidth
            ? Arc(centre: bearing, halfWidth: place.halfWidth) : place
    }
}
