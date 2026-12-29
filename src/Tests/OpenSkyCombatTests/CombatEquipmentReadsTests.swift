// The weapons an NPC fighter could hold, read from its inventory and actor values
// (docs/skyrim/combat/equipment.md#which-items-it-lists).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CombatEquipmentReadsTests {
    private static let foe = ReferenceKey.generated(7)
    private static let sword = FormID(0x800)
    private static let bow = FormID(0x801)

    private static func coordinator(_ world: FakeCoordinatorWorld) throws -> CombatCoordinator {
        let records = [(sword, UInt8(1)), (bow, UInt8(7))].map { item, animation in
            var fields = ESMFixture.field("EDID", ESMFixture.zstring("Weapon\(item.rawValue)"))
            fields += ESMFixture.field(
                "DATA", InventoryFixture.weaponData(value: 50, weight: 7, damage: 7)
            )
            fields += ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
                animation: animation, speed: 1, reach: 1, flags: 0
            ))
            return ESMFixture.record("WEAP", formID: item.rawValue, data: fields)
        }
        let items = try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: records))
        return CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items)
        )
    }

    /// The bow has no arrows, so it is left out.
    @Test func aCarriedSwordIsListedWithTheActorsOwnDamage() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = try Self.coordinator(world)
        let bonus = try #require(ActorValueIdentity.index(named: "Melee Damage"))
        world.values[Self.foe] = [bonus: 3]
        world.carried[Self.foe] = [Self.sword, Self.bow, Self.sword]
        let weapons = coordinator.loopWorld.combatEquipment(of: Self.foe).weapons
        #expect(weapons.map(\.item) == [Self.sword])
        let listed = try #require(weapons.first)
        #expect(listed.count == 1)
        #expect(listed.value == 50)
        #expect(listed.damageBonus == 3)
        #expect(!listed.isEquipped)
    }

    @Test func aWornSwordIsListedInTheHandThatHoldsIt() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = try Self.coordinator(world)
        world.carried[Self.foe] = [Self.sword]
        world.equipped[Self.foe] = [(item: Self.sword, temperLevel: 0)]
        let part = coordinator.loopWorld
        #expect(part.combatEquipment(of: Self.foe).weapons.map(\.heldIn) == [.rightHand])
        world.leftHands[Self.foe] = LeftHandHold(item: Self.sword)
        #expect(part.combatEquipment(of: Self.foe).weapons.map(\.heldIn) == [.leftHand])
    }

    /// The arrows that lie near a bow say how far it shoots.
    @Test func aBowOnTheGroundShootsTheArrowsBesideIt() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = try CombatCoordinator(
            world: world,
            data: CombatSessionData(
                combat: .synthetic, archery: .synthetic,
                items: CombatNPCArcherShotTests.archerItems()
            )
        )
        let reads = CombatEquipmentReads(owner: coordinator.loopWorld)
        var place = CombatWeaponPlace(
            reference: .generated(50), item: FormID(0x800), point: .zero, isOnGround: true
        )
        #expect(reads.found(place, by: Self.foe)?.ballisticRange == .infinity)
        place.arrows = CombatWeaponPlace.Arrows(
            reference: .generated(51), item: FormID(0x810), point: .zero, radius: 0
        )
        let range = try #require(reads.found(place, by: Self.foe)?.ballisticRange)
        #expect(range.isFinite && range > 0)
    }
}
