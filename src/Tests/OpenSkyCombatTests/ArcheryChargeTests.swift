// A bow pays its enchantment's charge when the arrow leaves, not when it lands.

import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import Testing

@MainActor
struct ArcheryChargeTests {
    private static let enchantment = ItemEnchantmentProfile(
        item: FormID(0x800), enchantment: .plugin(name: "base.esm", objectID: 0x801),
        parts: [], name: "Burning", castingType: .fireAndForget, delivery: .touch,
        type: .enchantment, capacity: 10, costPerUse: 1, wornRestriction: nil
    )

    @Test(arguments: [true, false]) func theArrowKeepsAnEnchantmentTheBowPaidFor(pays: Bool) {
        let world = FakeProjectileWorld()
        world.paysEnchantments = pays
        let runtime = ArcheryRuntime(
            settings: .synthetic,
            projectiles: ProjectileRuntime(settings: .synthetic, world: world),
            world: world
        )
        runtime.bow = MeleeWeaponProfile(
            damage: 7, reach: 1, weapon: FormID(0x800), handType: .bow,
            enchantment: Self.enchantment
        )
        runtime.arrow = ArcheryAmmunition(
            item: FormID(0x802), damage: 8,
            profile: ProjectileProfile(speed: 3600, gravityFactor: 0.35, range: 60000)
        )

        let arrow = runtime.loose()?.payload.arrow

        #expect(world.enchantmentPayers == [.player])
        #expect(world.enchantedHits.isEmpty)
        #expect(arrow != nil)
        #expect((arrow?.enchantment != nil) == pays)
    }
}
