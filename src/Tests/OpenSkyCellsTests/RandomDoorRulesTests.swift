// The random choices of a random door: every destination tried once, a pick from
// the candidates, and the landing in front of a door.

@testable import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldState
import simd
import Testing

struct RandomDoorRulesTests {
    @Test func everyDestinationIsTriedOnce() {
        var random = SplitMix64(seed: 7)
        let order = RandomDoorRules.tryOrder([1, 2, 3, 4, 5], using: &random)
        #expect(order.sorted() == [1, 2, 3, 4, 5])
    }

    @Test func theSameSeedTriesTheSameOrder() {
        var first = SplitMix64(seed: RandomDoorRules.seed(door: FormID(0x300), sequence: 4))
        var second = SplitMix64(seed: RandomDoorRules.seed(door: FormID(0x300), sequence: 4))
        #expect(RandomDoorRules.tryOrder(Array(0 ..< 8), using: &first)
            == RandomDoorRules.tryOrder(Array(0 ..< 8), using: &second))
    }

    @Test func anAutomaticDoorLandsThePlayerOutsideItsOwnDistance() {
        #expect(RandomDoorRules.landingDistance(autoActivateDistance: nil) == 150)
        #expect(RandomDoorRules.landingDistance(autoActivateDistance: 350) == 450)
        #expect(RandomDoorRules.landingDistance(autoActivateDistance: 20) == 150)
    }

    @Test func noCandidatePicksNothing() {
        var random = SplitMix64(seed: 1)
        #expect(RandomDoorRules.pick([Int](), using: &random) == nil)
        #expect(RandomDoorRules.pick([9], using: &random) == 9)
    }

    private static func search(
        _ destinations: [FormID], lastIndex: Int?, doors: [FormID: [Int]]
    ) -> (door: Int?, tried: Int?) {
        var random = SplitMix64(seed: 3)
        let query = RandomDoorRules.Query(
            destinations: destinations, location: FormID(1), lastIndex: lastIndex
        )
        return RandomDoorRules.search(query, using: &random) { doors[$0] ?? [] }
    }

    @Test func theSearchFindsTheOneDestinationWithADoor() {
        let found = Self.search(
            [FormID(2), FormID(3)], lastIndex: nil, doors: [FormID(3): [9]]
        )
        #expect(found.door == 9)
        #expect(found.tried == 1)
    }

    @Test func theSearchSkipsItsOwnCellAndTheDestinationUsedLast() {
        let own = Self.search([FormID(1)], lastIndex: nil, doors: [FormID(1): [9]])
        #expect(own.door == nil)
        #expect(own.tried == nil)
        let used = Self.search([FormID(2)], lastIndex: 0, doors: [FormID(2): [9]])
        #expect(used.door == nil)
        #expect(used.tried == 0)
    }

    @Test func aNewPairLinksBothWays() {
        let near = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x300)
        let far = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x400)
        let links = RandomDoorRules.links(near, far)
        #expect(links.map(\.key) == [near, far])
        #expect(links.map(\.link.door) == [far, near])
    }

    @Test func thePlayerLandsInFrontOfTheDoorFacingAway() {
        let door = PlacedReference.Placement(
            position: SIMD3(100, 100, 50), rotation: SIMD3(0, 0, 0)
        )
        let landing = RandomDoorRules.landing(before: door)
        #expect(simd_distance(landing.position, SIMD3(100, -50, 50)) < 0.001)
        #expect(abs(landing.rotation.z - .pi) < 0.001)
    }
}
