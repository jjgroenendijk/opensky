// The nearest point found on a navmesh path moves forward only
// (docs/skyrim/ai/navigation.md#off-the-path).

@testable import OpenSkyAIPackages
import simd
import Testing

struct NavmeshPathPlaceTests {
    /// 100 units along +x, then back along -x 40 units further north.
    private static func place() -> NavmeshPathPlace {
        NavmeshPathPlace(
            start: .zero, waypoints: [SIMD3(100, 0, 0), SIMD3(100, 40, 0), SIMD3(0, 40, 0)]
        )
    }

    @Test func theNextLegIsSearchedOnlyFromTenUnitsAway() {
        var place = Self.place()
        place.follow(SIMD3(50, 9, 0), countsHeight: false)
        #expect(place.leg == 0)
        #expect(place.distance == 9)
        place.follow(SIMD3(50, 30, 0), countsHeight: false)
        #expect(place.leg == 2)
        #expect(place.distance == 10)
    }

    @Test func thePlaceNeverMovesBack() {
        var place = Self.place()
        place.follow(SIMD3(80, 0, 0), countsHeight: false)
        place.follow(SIMD3(60, 0, 0), countsHeight: false)
        #expect(place.along == 0.8)
        #expect(place.distance == 20)
    }

    @Test func heightCountsOnlyForASwimmer() {
        var place = Self.place()
        place.follow(SIMD3(50, 0, 200), countsHeight: false)
        #expect(place.distance == 0)
        place.follow(SIMD3(50, 0, 200), countsHeight: true)
        #expect(place.distance > 100)
    }

    @Test func theRestIsMeasuredAlongThePath() {
        var place = Self.place()
        #expect(place.remaining(to: 2) == 240)
        place.follow(SIMD3(50, 0, 0), countsHeight: false)
        #expect(place.remaining(to: 0) == 50)
        #expect(place.remaining(to: 2) == 190)
        place.follow(SIMD3(50, 40, 0), countsHeight: false)
        #expect(place.remaining(to: 0) == nil)
        #expect(place.remaining(to: 2) == 50)
    }
}
