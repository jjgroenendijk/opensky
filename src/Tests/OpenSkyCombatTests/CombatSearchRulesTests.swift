// The points, the area, and the map of a combat search, and the timers of one member
// (docs/skyrim/combat/search.md).

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct CombatSearchRulesTests {
    private static func tile(_ index: Int, at centre: SIMD3<Float>) -> NavigationSearchTile {
        NavigationSearchTile(
            id: NavigationTriangleID(navmesh: FormID(1), triangle: index), centre: centre,
            openEdges: 1
        )
    }

    // MARK: - Points

    @Test func ofTwoNearPointsTheFresherStays() {
        var points = CombatSearchPoints()
        points.add(.lastKnown(wasSeen: false), at: .zero)
        // A quarter of the height counts, so this is 100 away.
        points.add(.hit, at: [0, 0, 400])
        #expect(points.points.map(\.secondsLeft) == [50])
        points.add(.heard, at: .zero)
        #expect(points.points.map(\.secondsLeft) == [50])
        points.add(.heard, at: [200, 0, 0])
        #expect(points.byUrgency.map(\.secondsLeft) == [50, 40])
        points.advance(by: 45)
        #expect(points.points.count == 1)
        points.check([0, 200, 400])
        #expect(points.isEmpty)
    }

    // MARK: - The area

    @Test func theAreaLiesRoundThePointsByTheirTimeLeft() throws {
        var points = CombatSearchPoints()
        points.add(.heard, at: .zero)
        points.add(.heard, at: [2000, 0, 0])
        let first = try #require(CombatSearchArea.area(
            of: points, old: nil, members: [], isIndoors: false
        ))
        #expect(first.centre.x == 1000)
        #expect(first.radius == 1280)

        // The old centre has a weight of 20 s, next to twice 40 s.
        let old = NavigationSearchArea(centre: [1000, 500, 0], radius: 1280)
        let next = try #require(CombatSearchArea.area(
            of: points, old: old, members: [], isIndoors: true
        ))
        #expect(abs(next.centre.y - 100) < 0.01)
        #expect(abs(next.radius - 1261) < 0.1)
        points.clear()
        #expect(
            CombatSearchArea.area(of: points, old: old, members: [], isIndoors: false) == old
        )
    }

    @Test func aCentreFarFromTheStrongestPointIsPulledBack() throws {
        var points = CombatSearchPoints()
        points.add(.hit, at: .zero)
        points.add(.heard, at: [6000, 0, 0])
        let area = try #require(CombatSearchArea.area(
            of: points, old: nil, members: [], isIndoors: true
        ))
        #expect(area.radius == 1280)
        #expect(abs(area.centre.x - 1280) < 0.01)
    }

    @Test func withoutPointsTheMembersNearTheirTargetsCountMore() throws {
        let members = [
            CombatSearchWeight.member(at: .zero, targetDistance: 0),
            CombatSearchWeight.member(at: [1010, 0, 0], targetDistance: 5000)
        ]
        let area = try #require(CombatSearchArea.area(
            of: CombatSearchPoints(), old: nil, members: members, isIndoors: false
        ))
        #expect(abs(area.centre.x - 10) < 0.01)
        #expect(CombatSearchArea.area(
            of: CombatSearchPoints(), old: nil, members: [], isIndoors: false
        ) == nil)
    }

    // MARK: - The map

    @Test func theMapFollowsOnlyALargerChangeAndKeepsItsMarks() {
        let tiles = (0 ..< 3).map { Self.tile($0, at: [Float($0) * 100, 0, 0]) }
        let area = NavigationSearchArea(centre: .zero, radius: 1280)
        var map = CombatSearchMap(area: area, tiles: tiles)
        map.mark([tiles[0].id, tiles[1].id])
        #expect(map.unseen == [tiles[2]])
        #expect(!map.isFull)
        #expect(!map.follows(NavigationSearchArea(centre: [64, 0, 0], radius: 1408)))
        let next = NavigationSearchArea(centre: [65, 0, 0], radius: 1280)
        #expect(map.follows(next))
        map.move(to: next, tiles: Array(tiles.dropFirst()))
        #expect(map.seen == [tiles[1].id])
        map.mark([tiles[2].id])
        #expect(map.isFull)
        map.clearMarks()
        #expect(map.seen.isEmpty)
    }

    // MARK: - One member

    @Test func onlyAPointWithAsMuchTimeBreaksOffAStep() {
        var points = CombatSearchPoints()
        points.add(.heard, at: .zero)
        var searcher = CombatSearcher(newestPoint: points.newestID)
        searcher.pointSeconds = 45
        let quarter = CombatSearcher.newPointSeconds
        var isNew = searcher.hearsOfNewPoint(points, seconds: quarter)
        #expect(!isNew)
        points.add(.heard, at: [1000, 0, 0])
        isNew = searcher.hearsOfNewPoint(points, seconds: quarter)
        #expect(!isNew, "40 s are less than 45")
        points.add(.hit, at: [2000, 0, 0])
        isNew = searcher.hearsOfNewPoint(points, seconds: quarter / 2)
        #expect(!isNew, "the test comes every quarter of a second")
        isNew = searcher.hearsOfNewPoint(points, seconds: quarter)
        #expect(isNew)
        isNew = searcher.hearsOfNewPoint(points, seconds: quarter)
        #expect(!isNew)
    }

    @Test func aGoalWithMoreWaysOutIsSeenFromFurther() {
        #expect((0 ... 3).map(CombatSearcher.seenDistance(openEdges:)) == [512, 256, 384, 512])
    }

    @Test func aDetectionEventIsNewLaterAndElsewhere() {
        var search = CombatGroupSearch()
        #expect(search.isNew(.zero, at: 10))
        search.lastHeard = CombatSearchHeard(place: .zero, time: 10)
        #expect(!search.isNew([100, 0, 0], at: 11))
        #expect(!search.isNew([64, 0, 0], at: 12))
        #expect(search.isNew([100, 0, 0], at: 12))
    }
}
