// Which parts of an arrow's model show
// (docs/skyrim/items/dropped-items.md#arrows-and-bolts-on-the-ground).

@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct AmmunitionLookTests {
    @Test func oneArrowOnTheGroundHasNoQuiver() {
        let look = AmmunitionLook.pile(1)
        #expect(look.hides("arrowquiver"))
        #expect(!look.hides("Arrow:0"))
        #expect(!look.hides(nil, isAddOnNode: true))
        #expect(!look.dropsRootBody)
    }

    /// A quiver of three shows its arrows 1 and 2 beside the loose one.
    @Test func aQuiverShowsOneArrowLessThanItsCount() {
        let look = AmmunitionLook.pile(3)
        #expect(["Arrow1", "Arrow2", "Arrow3", "Arrow5"].map { look.hides($0) }
            == [false, false, true, true])
        #expect(!look.hides("ArrowQuiver") && !look.hides("Arrow:0"))
        #expect(look.dropsRootBody)
        #expect(!AmmunitionLook.pile(20).hides("Arrow20"))
    }

    @Test func aLandedArrowLosesItsTrail() {
        #expect(AmmunitionLook.landed.hides("AddOnNode99", isAddOnNode: true))
        #expect(AmmunitionLook.landed.hides("ArrowQuiver"))
        #expect(!AmmunitionLook.landed.hides("IronArrowFlight:0"))
        #expect(!AmmunitionLook.landed.dropsRootBody)
    }

    @Test func looksThatDrawAlikeShareACacheKey() {
        #expect(AmmunitionLook.pile(20).cacheKey == AmmunitionLook.pile(500).cacheKey)
        #expect(AmmunitionLook.pile(0).cacheKey == AmmunitionLook.pile(1).cacheKey)
        #expect(AmmunitionLook.pile(1).cacheKey != AmmunitionLook.landed.cacheKey)
    }
}
