// The reach of a sandbox place in the search for a talking partner.

@testable import OpenSkyQuests
import simd
import Testing

struct SocialTalkPlaceTests {
    @Test func theReachIsTheRadiusFlatAndInHeight() {
        let place = SocialTalkPlace(center: SIMD3(10, 0, 0), radius: 300)
        #expect(place.contains(SIMD3(10, 300, 300)))
        #expect(!place.contains(SIMD3(10, 301, 0)))
        #expect(!place.contains(SIMD3(10, 0, 301)))
    }

    @Test func aSmallPlaceStillReachesAHundredUnits() {
        let place = SocialTalkPlace(center: .zero, radius: 20)
        #expect(place.contains(SIMD3(100, 0, 100)))
        #expect(!place.contains(SIMD3(101, 0, 0)))
        #expect(!place.contains(SIMD3(0, 0, -101)))
    }

    @Test func theCentreChangesOnlyTheSmallestFlatReach() {
        let chair = SocialTalkPlace(center: .zero, radius: 20, minimumFlatReach: 150)
        #expect(chair.contains(SIMD3(150, 0, 100)))
        #expect(!chair.contains(SIMD3(0, 0, 101)))
        let marker = SocialTalkPlace(center: .zero, radius: 20, minimumFlatReach: 50)
        #expect(!marker.contains(SIMD3(51, 0, 0)))
        #expect(marker.contains(SIMD3(50, 0, 100)))
    }
}
