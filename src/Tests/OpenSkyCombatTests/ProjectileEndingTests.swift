// How an impact ends an arrow or a missile.
// See docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import Testing

struct ProjectileEndingTests {
    private static let wood = FormID(0x0001_0001)
    private static let stone = FormID(0x0001_0002)

    private static func ending(_ contact: ProjectileEnding.Contact) -> ProjectileEnding {
        var arrows = ArrowSettings()
        arrows.holdingMaterials = [wood]
        return ProjectileEnding.of(contact, arrows: arrows)
    }

    @Test func theMaterialDecidesWithoutAnImpactResult() {
        #expect(Self.ending(.init(material: Self.wood)) == .sticks)
        #expect(Self.ending(.init(material: Self.stone)) == .bounces)
        #expect(Self.ending(.init()) == .vanishes)
        #expect(Self.ending(.init(isArrow: false, material: Self.wood)) == .vanishes)
    }

    @Test func theImpactResultComesFirst() {
        #expect(Self.ending(.init(result: 1, material: Self.wood)) == .vanishes)
        #expect(Self.ending(.init(result: 2, material: Self.wood)) == .bounces)
        #expect(Self.ending(.init(result: 3, material: Self.stone)) == .sticks)
        #expect(Self.ending(.init(result: 3, isActor: true, material: Self.wood)) == .vanishes)
        #expect(Self.ending(.init(result: 4, isArrow: false, material: Self.stone)) == .sticks)
    }

    @Test func aShieldHoldsByItsOwnMaterialUnlessItDeflects() {
        let shield = ShieldStrike(material: Self.wood)
        #expect(Self.ending(.init(material: Self.stone, shield: shield)) == .sticks)
        #expect(Self.ending(.init(shield: shield, isDeflected: true)) == .bounces)
    }
}
