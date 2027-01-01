// Which event an NPC's draw sends, and when its drawn hands count as magic.
// Shared setup is in `CombatLoopFixture`.

@testable import OpenSkyActorsInterface
@testable import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyMagicInterface
import Testing

@MainActor
struct DrawIdleTests {
    private typealias Fixture = CombatLoopFixture

    private static func enchantment(_ type: MagicEffectCastingType) -> ItemEnchantmentProfile {
        ItemEnchantmentProfile(
            item: FormID(0x0001_397E), enchantment: .plugin(name: "base.esm", objectID: 0x801),
            parts: [], name: "Burning", castingType: type, delivery: .touch,
            type: .enchantment, capacity: 10, costPerUse: 1, wornRestriction: nil
        )
    }

    private static func sword(_ type: MagicEffectCastingType?) -> MeleeWeaponProfile {
        MeleeWeaponProfile(
            damage: 10, reach: 1, handType: .sword, enchantment: type.map(enchantment)
        )
    }

    @Test func theIdleOfTheActorNamesTheDrawEvent() {
        let (runtime, world) = Fixture.session()
        world.drawEvents[Fixture.opponent] = "combatStanceStart"
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)
        let events = world.actorEvents.filter { $0.key == Fixture.opponent }.map(\.name)
        #expect(events.contains("combatStanceStart"))
        #expect(!events.contains(CombatGraphNames.weapEquip))
    }

    @Test(arguments: [
        (MagicEffectCastingType.fireAndForget, Int32(1)), (.constantEffect, 0), (nil, 0)
    ] as [(MagicEffectCastingType?, Int32)])
    func anEnchantedSwordCountsAsMagic(type: MagicEffectCastingType?, value: Int32) {
        let (runtime, world) = Fixture.session()
        world.weapons[Fixture.opponent] = Self.sword(type)
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)
        let hands = world.actorVariables[Fixture.opponent]
        #expect(hands?[CombatGraphNames.magicEquipped] == .int(value))
        #expect(hands?[CombatGraphNames.rightHandEquipped] == .int(1))
    }

    @Test func aStaffWithoutAnEnchantmentIsNoMagic() {
        #expect(!MeleeWeaponProfile(damage: 1, reach: 1, handType: .staff).isReadyToCast)
        #expect(MeleeWeaponProfile(damage: 1, reach: 1, handType: .spell).isReadyToCast)
    }
}
