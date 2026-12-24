// What a teammate's held items score: temper, skill, and perks for armour, and the skill
// factor for a weapon.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
import OpenSkyProgressionInterface
import OpenSkyWorldState
import Testing

@MainActor
struct GearScoreTests {
    private static let light = FormID(0x10)
    private static let heavy = FormID(0x11)
    private static let robes = FormID(0x12)
    private static let sword = FormID(0x20)
    private static let follower = InventoryHolder(key: .generated(1), owner: .generated)
    /// The One-Handed actor value.
    private static let oneHanded: Int32 = 6

    private static func armour(_ id: FormID, type: UInt32, rating: UInt32) -> Data {
        var template = Data()
        template.appendUInt32(1 << 2)
        template.appendUInt32(type)
        var dnam = Data()
        dnam.appendUInt32(rating * 100)
        return ESMFixture.record(
            "ARMO",
            formID: id.rawValue,
            data: ESMFixture.field("BOD2", template)
                + ESMFixture.field("DATA", InventoryFixture.valueWeightData(value: 100, weight: 1))
                + ESMFixture.field("DNAM", dnam)
        )
    }

    private static func inventory() throws -> InventoryRuntime {
        let weapon = ESMFixture.record(
            "WEAP",
            formID: sword.rawValue,
            data: ESMFixture.field(
                "DATA",
                InventoryFixture.weaponData(value: 25, weight: 9, damage: 7)
            )
                + ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
                    animation: 1, speed: 1, reach: 1, flags: 0, skill: oneHanded
                ))
        )
        let armour = armour(light, type: 0, rating: 20) + armour(heavy, type: 1, rating: 22)
            + armour(robes, type: 2, rating: 0)
        let plugin = ESMFixture.tes4() + ESMFixture.topGroup("ARMO", contents: armour)
            + ESMFixture.topGroup("WEAP", contents: weapon)
        return try InventoryRuntime(
            store: WorldStateStore(),
            baselines: InventoryBaselineResolver.build(from: ESMFile(data: plugin))
        )
    }

    private static func gear(
        in inventory: InventoryRuntime, world: InventoryCoordinatorTests.FakeWorld
    ) -> [FormID: HeldGear] {
        let scorer = InventoryCoordinator.TeammateGearScorer(
            world: world, inventory: inventory, settings: .vanilla, teammate: follower
        )
        return Dictionary(uniqueKeysWithValues: scorer.heldGear().map { ($0.id, $0) })
    }

    @Test func anArmourCardNamesTheSkillOfItsWeightClass() throws {
        let items = try WorldItemRuntime(
            inventory: Self.inventory(),
            references: FakeWorldReferences(entries: [], cell: WorldItemRuntimeTests.cell)
        )
        let world = InventoryCoordinatorTests.FakeWorld()
        let coordinator = InventoryCoordinator(
            world: world, lockWorld: FakeLockWorld(), data: InventorySessionData(items: items)
        )
        #expect(coordinator.itemCards.itemCard(for: Self.light)?.warmthChange == nil)
        let skill = { (item: FormID) in coordinator.itemCards.itemCard(for: item)?.skillText }
        #expect(skill(Self.light) == "Light Armor")
        #expect(skill(Self.heavy) == "Heavy Armor")
        #expect(skill(Self.robes)?.isEmpty == true, "clothing has no skill")
        #expect(skill(Self.sword) == nil)
        #expect(coordinator.world.skillName(at: -1).isEmpty)
        #expect(coordinator.itemCards.itemCard(for: Self.light)?.warmth == nil)
        world.warmthKeywords = [Self.light: ["ArmorBoots"], Self.heavy: ["ArmorCuirass"]]
        #expect(coordinator.itemCards.itemCard(for: Self.light)?.warmth == 13)
        #expect(coordinator.itemCards.itemCard(for: Self.light)?.warmthChange == 13)
        items.inventory.equip(Self.heavy, on: .player)
        #expect(coordinator.itemCards.itemCard(for: Self.light)?.warmthChange == 13 - 27)
        #expect(coordinator.itemCards.itemCard(for: Self.heavy)?.warmthChange == 0)
        #expect(coordinator.itemCards.itemCard(for: Self.sword)?.warmth == nil)
    }

    @Test func armourScoresItsTemperTheSkillAndThePerks() throws {
        let inventory = try Self.inventory()
        try inventory.add(Self.light, count: 1, to: Self.follower)
        try inventory.add(Self.heavy, count: 1, to: Self.follower)
        try inventory.add(Self.robes, count: 1, to: Self.follower)
        let world = InventoryCoordinatorTests.FakeWorld()
        let lightSkill = try #require(ActorValueIdentity.index(named: "Light Armor"))
        world.actorValues[lightSkill] = 50
        world.perkFactors[.modArmorRating] = 2
        let plain = Self.gear(in: inventory, world: world)
        let lightScore = try #require(plain[Self.light]?.armourScore)
        let heavyScore = try #require(plain[Self.heavy]?.armourScore)
        #expect(abs(lightScore - 20 * 1.75 * 2) < 0.001)
        #expect(abs(heavyScore - 22 * 2) < 0.001)
        #expect(plain[Self.robes]?.armourScore == 0)
        #expect(plain[Self.light]?.goldValue == 100)
        #expect(plain[Self.light]?.isGiven == true)
        inventory.editCopy(of: Self.heavy, in: Self.follower, where: { _ in true }, {
            $0.level = 1
        })
        // Fine body armour adds 2.
        let tempered = Self.gear(in: inventory, world: world)
        let temperedScore = try #require(tempered[Self.heavy]?.armourScore)
        #expect(abs(temperedScore - 24 * 2) < 0.001)
        #expect((tempered[Self.heavy]?.goldValue ?? 0) > 100)
    }

    /// The weapon skill counts, the temper does not.
    @Test func aWeaponScoresTheSkillAlone() throws {
        let inventory = try Self.inventory()
        try inventory.add(Self.sword, count: 1, to: Self.follower)
        let world = InventoryCoordinatorTests.FakeWorld()
        world.actorValues[Self.oneHanded] = 50
        let sword = Self.gear(in: inventory, world: world)[Self.sword]
        #expect(sword?.skillFactor == 2)
        #expect(sword?.armourScore == nil)
    }

    @Test func theInstallSettingsReplaceTheDefaults() throws {
        let store = try GameSettingFixture.store([
            "fArmorRatingBase": .float(2), "fArmorRatingMax": .float(4),
            "fDamageSkillMin": .float(3), "fDamageSkillMax": .float(5)
        ])
        let settings = GearScoreSettings.resolve(store: store)
        #expect(settings.armourFactor(skill: 50) == 3)
        #expect(settings.damageFactor(skill: 100) == 5)
    }
}
