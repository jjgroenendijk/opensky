// Which horse comes along on a fast travel (docs/skyrim/world/mount-travel.md).

import OpenSkyFormatsESM
@testable import OpenSkyPlayer
import simd
import Testing

struct MountTravelRuleTests {
    private static let own = ReferenceKey.generated(1)
    private static let stolen = ReferenceKey.generated(2)

    private static func plan(
        ridden: ReferenceKey? = nil, last: ReferenceKey? = nil, lastIn: String? = nil,
        from start: String? = "Tamriel", hasMarker: Bool = false
    ) -> MountTravelPlan {
        var facts = MountTravelFacts(
            start: start, destination: "Tamriel", hasHorseMarker: hasMarker
        )
        facts.riddenMount = ridden
        facts.lastHorse = last
        facts.lastHorseWorldspace = lastIn
        return MountTravelRule.plan(facts)
    }

    private static func moves(
        _ horse: ReferenceKey, _ place: MountTravelPlan.Place, ridesOn: Bool = false
    ) -> MountTravelPlan {
        MountTravelPlan(ridesOn: ridesOn, horseMove: .init(horse: horse, place: place))
    }

    @Test func theRiderStaysOnInTheSameSpace() {
        #expect(Self.plan(ridden: Self.own, last: Self.own, lastIn: "Tamriel")
            == MountTravelPlan(ridesOn: true))
        #expect(Self.plan(ridden: Self.own) == MountTravelPlan(ridesOn: true))
        #expect(Self.plan(ridden: Self.stolen, last: Self.own, lastIn: "Tamriel", hasMarker: true)
            == Self.moves(Self.own, .marker, ridesOn: true))
    }

    /// The last ridden horse decides, also for a trip inside one worldspace.
    @Test func anotherSpaceTakesTheRiderOff() {
        #expect(Self.plan(ridden: Self.own, from: "Solstheim") == MountTravelPlan())
        #expect(Self.plan(ridden: Self.own, from: "Solstheim", hasMarker: true)
            == Self.moves(Self.own, .marker))
        #expect(Self.plan(
            ridden: Self.stolen, last: Self.own, lastIn: "Solstheim", hasMarker: true
        ) == Self.moves(Self.own, .marker))
    }

    @Test func aPlayerOnFootIsFollowedByTheLastHorse() {
        #expect(Self.plan(last: Self.own, lastIn: "Tamriel") == Self.moves(Self.own, .beside))
        #expect(Self.plan(last: Self.own, lastIn: "Solstheim") == MountTravelPlan())
        #expect(Self.plan(last: Self.own, lastIn: "Solstheim", hasMarker: true)
            == Self.moves(Self.own, .marker))
        #expect(
            Self.plan(last: Self.own, lastIn: "Tamriel", from: nil, hasMarker: true)
                == MountTravelPlan(),
            "the player starts indoors"
        )
        #expect(Self.plan() == MountTravelPlan())
    }

    /// Facing north, the right is east; facing east, it is south.
    @Test func besideIsToTheRight() {
        let north = MountTravelRule.placeBeside(SIMD3(10, 20, 30), heading: 0)
        #expect(simd_distance(north, SIMD3(138, 20, 30)) < 0.01)
        let east = MountTravelRule.placeBeside(.zero, heading: .pi / 2)
        #expect(simd_distance(east, SIMD3(0, -128, 0)) < 0.01)
    }
}
