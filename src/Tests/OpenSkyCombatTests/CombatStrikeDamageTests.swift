// The damage of a hit before armour, with the examples of
// docs/skyrim/combat/melee-damage.md#the-order-of-the-terms.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyProgressionInterface
import Testing

@MainActor
struct CombatStrikeDamageTests {
    private static let foe = ReferenceKey.generated(1)
    private static let sword = FormID(0x800)

    /// The Iron Sword's damage 7, with a critical damage of 3.
    private static func items() throws -> ItemDefinitionStore {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("Sword"))
        fields += ESMFixture.field(
            "DATA", InventoryFixture.weaponData(value: 25, weight: 9, damage: 7)
        )
        fields += ESMFixture.field(
            "DNAM", InventoryFixture.weaponDNAM(animation: 1, speed: 1, reach: 1, flags: 0)
        )
        fields += ESMFixture.field(
            "CRDT", InventoryFixture.criticalData(sse: true, damage: 3, spell: 0)
        )
        return try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: [
            ESMFixture.record("WEAP", formID: sword.rawValue, data: fields)
        ]))
    }

    private static func damage(
        of blow: CombatBlow, in world: FakeCoordinatorWorld
    ) throws -> Float {
        let target = blow.attacker == .player ? foe : ReferenceKey.player
        let coordinator = try CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items())
        )
        return try #require(coordinator.shared.strikes.strike(blow, on: target).damage)
    }

    private static func attack(_ multiplier: Float) -> RaceAttack.Properties {
        var data = RaceAttack.Properties()
        data.damageMultiplier = multiplier
        return data
    }

    private static func near(_ lhs: Float, _ rhs: Float) -> Bool {
        abs(lhs - rhs) < 0.001
    }

    @Test func bareHandsUseTheActorValueAndTheAttacksMultiplier() throws {
        let world = FakeCoordinatorWorld()
        world.values[Self.foe] = [ActorValueIndex.unarmedDamage: 5]
        var bite = CombatBlow(attacker: Self.foe, handType: .handToHand)
        #expect(try Self.damage(of: bite, in: world) == 5)
        world.attackDatas[Self.foe] = ["attackPowerForward": Self.attack(1.5)]
        bite.kind = .power
        bite.attackEvent = "attackPowerForward"
        #expect(try Self.damage(of: bite, in: world) == 7.5)
    }

    @Test func aCriticalPunchDoublesTheRunningDamage() throws {
        let world = FakeCoordinatorWorld()
        world.values[Self.foe] = [ActorValueIndex.unarmedDamage: 4]
        world.attackDatas[Self.foe] = [
            CombatGraphNames.attackPowerStartInPlace: Self.attack(2)
        ]
        world.perkAddends[.calculateCriticalChance] = 100
        var punch = CombatBlow(attacker: Self.foe, handType: .handToHand)
        #expect(try Self.damage(of: punch, in: world) == 8)
        punch.kind = .power
        #expect(try Self.damage(of: punch, in: world) == 16)
    }

    /// MeleeDamage and the critical damage are not scaled by the skill or the attack data.
    @Test func aSwordTakesTheSkillThenTheAttacksMultiplier() throws {
        let world = FakeCoordinatorWorld()
        world.detects[Self.foe] = [.player]
        let oneHanded = try #require(ActorValueIdentity.index(named: "One-Handed"))
        world.values[.player] = [oneHanded: 20]
        world.attackDatas[.player] = [
            CombatGraphNames.attackPowerStartInPlace: Self.attack(2)
        ]
        var swing = CombatBlow(
            attacker: .player, weapon: Self.sword, handType: .sword, baseDamage: 7
        )
        #expect(try Self.near(Self.damage(of: swing, in: world), 7.7))
        swing.kind = .power
        #expect(try Self.near(Self.damage(of: swing, in: world), 15.4))
        world.values[.player]?[ActorValueIndex.meleeDamage] = 3
        #expect(try Self.near(Self.damage(of: swing, in: world), 18.4))
        world.perkAddends[.calculateCriticalChance] = 100
        #expect(try Self.near(Self.damage(of: swing, in: world), 21.4))
        swing.tempering = 1
        #expect(try Self.near(Self.damage(of: swing, in: world), 23.6))
    }

    @Test func theReferenceScaleCounts() throws {
        let world = FakeCoordinatorWorld()
        world.referenceScales[Self.foe] = 1.5
        let swing = CombatBlow(
            attacker: Self.foe, weapon: Self.sword, handType: .sword, baseDamage: 10
        )
        #expect(try Self.damage(of: swing, in: world) == 15)
    }

    /// The bow already counted the skill, and an arrow has no attack data.
    @Test func anArrowStartsFromTheDamageItLeftWith() throws {
        let world = FakeCoordinatorWorld()
        world.detects[Self.foe] = [.player]
        let archery = try #require(ActorValueIdentity.index(named: "Archery"))
        world.values[.player] = [archery: 100]
        world.attackDatas[.player] = [CombatGraphNames.attackStart: Self.attack(9)]
        world.perkFactors[.modAttackDamage] = 1.5
        var arrow = CombatBlow(attacker: .player, weapon: Self.sword, handType: .bow)
        arrow.launchDamage = 20
        #expect(try Self.damage(of: arrow, in: world) == 30)
    }

    /// A blow a package lets land without damage stays harmless whatever the perks add.
    @Test func aHarmlessBlowGetsNoTerms() throws {
        let world = FakeCoordinatorWorld()
        world.values[Self.foe] = [ActorValueIndex.unarmedDamage: 5]
        world.perkAddends[.calculateWeaponDamage] = 20
        var blow = CombatBlow(attacker: Self.foe, handType: .handToHand)
        blow.dealsDamage = false
        #expect(try Self.damage(of: blow, in: world) == 0)
    }
}
