// What the combat loop's world reads for one actor's combat strength
// (docs/skyrim/combat/strength.md#one-actors-strength).

import Foundation
@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMagicInterface
import Testing

@MainActor
struct CombatLoopWorldPartStrengthTests {
    private static let foe = ReferenceKey.generated(7)

    private static func coordinator(_ world: FakeCoordinatorWorld) throws -> CombatCoordinator {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("Sword"))
        fields += ESMFixture.field(
            "DATA", InventoryFixture.weaponData(value: 50, weight: 7, damage: 7)
        )
        fields += ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
            animation: 1, speed: 1, reach: 1, flags: 0
        ))
        let sword = ESMFixture.record("WEAP", formID: 0x800, data: fields)
        let items = try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: [sword]))
        return CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items)
        )
    }

    /// A sword of damage 7 and speed 1 gives 7. A readied fire-and-forget spell of
    /// magnitude 30 and cast time 2 s gives 30 / (2 + 1) = 10.
    @Test func anActorsStrengthReadsItsWeaponSpellAndHealth() throws {
        let world = FakeCoordinatorWorld()
        world.equipped[Self.foe] = [(item: FormID(0x800), temperLevel: 0)]
        world.healths[Self.foe] = (current: 40, maximum: 50)
        let bolt = try MagicSourceFixture.spell(magnitude: 30, charge: 2)
        world.magicPort.held[Self.foe] = [bolt]
        let part = try Self.coordinator(world).loopWorld

        let facts = try #require(part.combatStrengthFacts(of: Self.foe, best: nil))

        #expect(facts.attackFigures == [7, 10])
        #expect(facts.health == 40)
        let factors = part.combatArmourFactors
        #expect(factors.scaling.isFinite && factors.base.isFinite)
    }

    @Test func theWeaponSkillOfAnNPCRaisesItsWeaponFigure() throws {
        let world = FakeCoordinatorWorld()
        world.equipped[Self.foe] = [(item: FormID(0x800), temperLevel: 0)]
        world.healths[Self.foe] = (current: 40, maximum: 50)
        let oneHanded = try #require(ActorValueIdentity.index(named: "One-Handed"))
        world.values[Self.foe] = [oneHanded: 100]
        let part = try Self.coordinator(world).loopWorld
        #expect(part.combatStrengthFacts(of: Self.foe, best: nil)?.attackFigures == [21])
    }

    @Test func theFirstEntryOfTheAttackListCounts() throws {
        let world = FakeCoordinatorWorld()
        world.healths[Self.foe] = (current: 40, maximum: 50)
        let bolt = try MagicSourceFixture.spell(magnitude: 30, charge: 2)
        world.magicPort.sources[Self.foe] = [bolt]
        let part = try Self.coordinator(world).loopWorld
        let facts = part.combatStrengthFacts(of: Self.foe, best: .spell(bolt.key))
        #expect(facts?.attackFigures.isEmpty == true)
        #expect(facts?.inventoryBest == 10)
        #expect(part.combatStrengthFacts(of: Self.foe, best: .potion(FormID(1)))?
            .inventoryBest == nil)
    }

    @Test func anActorWithoutHealthHasNoStrength() throws {
        let part = try Self.coordinator(FakeCoordinatorWorld()).loopWorld
        #expect(part.combatStrengthFacts(of: Self.foe, best: nil) == nil)
    }
}
