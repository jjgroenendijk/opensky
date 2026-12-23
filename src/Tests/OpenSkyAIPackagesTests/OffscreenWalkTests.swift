// The walk of an unloaded actor: over its path by speed and time, through doors, to the radius.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

struct OffscreenWalkTests {
    private static func outside(_ x: Float, _ y: Float = 0) -> OffscreenPlace {
        let point = SIMD3<Float>(x, y, 0)
        return OffscreenPlace(
            location: .exterior(CellCoordinate(containing: point)), worldspace: "Tamriel",
            point: point
        )
    }

    private static let room = OffscreenPlace(
        location: .interior(FormID(0x900)), worldspace: nil, point: SIMD3(5, 5, 0)
    )

    private static func walk(
        to goal: OffscreenPlace, within radius: Float = 0, along points: [OffscreenPathPoint]
    ) -> OffscreenWalk {
        var walk = OffscreenWalk(to: goal, within: radius)
        walk.path = .points(points)
        return walk
    }

    /// A 200-unit walk with a radius of 0 ends 35 units before its goal.
    @Test func aWalkStopsWithinItsRadius() {
        let goal = Self.outside(200)
        var walk = Self.walk(to: goal, along: [OffscreenPathPoint(place: goal)])
        var place = Self.outside(0)
        #expect(walk.advance(&place, by: 100) { _ in false } == nil)
        #expect(place.point.x == 100)
        #expect(abs((place.heading ?? 0) - .pi / 2) < 0.001, "it faces east")
        #expect(abs((walk.advance(&place, by: 100) { _ in false } ?? 0) - 35) < 0.2)
        #expect(abs(place.point.x - 165) < 0.2)
    }

    @Test func aWalkTurnsAtEachPointAndChangesItsCell() {
        let goal = Self.outside(5000, 1000)
        var walk = Self.walk(to: goal, along: [
            OffscreenPathPoint(place: Self.outside(5000)), OffscreenPathPoint(place: goal)
        ])
        var place = Self.outside(4000)
        #expect(walk.advance(&place, by: 1500) { _ in false } == nil)
        #expect(place.point == SIMD3(5000, 500, 0))
        #expect(place.location == .exterior(CellCoordinate(x: 1, y: 0)))
        #expect(abs(place.heading ?? 1) < 0.001, "it faces north")
    }

    /// A radius never ends a walk before the door to its goal.
    @Test func aDoorIsPassedAtOnceAndEndsTheWalkInALoadedCell() {
        let points = [
            OffscreenPathPoint(place: Self.outside(100)),
            OffscreenPathPoint(place: Self.room, isArrival: true),
            OffscreenPathPoint(place: Self.room.moved(to: SIMD3(5, 105, 0)))
        ]
        var place = Self.outside(0)
        var walk = Self.walk(to: Self.room, within: 5000, along: points)
        #expect(walk.advance(&place, by: 50) { _ in false } == nil)
        #expect(place.location == Self.outside(0).location)
        #expect(walk.advance(&place, by: 60) { _ in false } == 10)
        #expect(place == Self.room)

        place = Self.outside(0)
        walk = Self.walk(to: Self.room, along: points)
        #expect(walk.advance(&place, by: 500) { $0.location == Self.room.location } == 400)
        #expect(place == Self.room, "the full version walks on from here")
    }

    @Test func aWalkWithoutAnAnswerMovesNobody() {
        var walk = OffscreenWalk(to: Self.outside(100), within: 50)
        var place = Self.outside(0)
        #expect(walk.advance(&place, by: 500) { _ in false } == nil)
        walk.path = .noRoute
        #expect(walk.advance(&place, by: 500) { _ in false } == nil)
        #expect(place == Self.outside(0))
    }

    /// A new path is needed over 300 units, or 100 when the goal is an actor.
    @Test func theGoalFollowsItsReference() {
        let walk = OffscreenWalk(to: Self.outside(0), within: 0)
        #expect(walk.leads(to: Self.outside(300)))
        #expect(!walk.leads(to: Self.outside(301)))
        var actor = Self.outside(150)
        actor.reference = PackagePlaceReference(key: .player, kind: .actor)
        #expect(!walk.leads(to: actor))
        #expect(!walk.leads(to: Self.room))
    }

    @Test func aPlaceReachesByItsRadiusAndKind() {
        var area = Self.outside(0)
        #expect(!Self.outside(40).isInside(area))
        area.reference = PackagePlaceReference(key: .player, kind: .marker)
        #expect(Self.outside(50).isInside(area))
        #expect(!Self.outside(51).isInside(area))
        #expect(!Self.room.isInside(area))
        var high = Self.outside(0)
        high.point.z = 101
        #expect(!high.isInside(area), "100 units up and down")
        area.radius = OffscreenPlace.wholeCell
        #expect(Self.outside(4000).isInside(area))
        #expect(!Self.outside(4200).isInside(area))
        #expect(area.packagePlace.radius > 0)
    }
}
