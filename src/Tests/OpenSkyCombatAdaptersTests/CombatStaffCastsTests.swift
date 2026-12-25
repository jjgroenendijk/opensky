// An NPC's held staff is a spell option while its charge covers one cast, and it casts
// from its hand without being readied (docs/skyrim/combat/equipment.md).

import OpenSkyActorsInterface
import OpenSkyCombat
import OpenSkyCombatAdapters
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct CombatStaffCastsTests {
    private let host = CombatHost()
    private var adapter: CombatWorldAdapter {
        CombatWorldAdapter(game: host)
    }

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    /// A staff enchantment that costs 40 charge a cast.
    private static func staff() throws -> ResolvedSpell {
        let record = try MagicEffectFixture.record(
            type: "ENCH", formID: 0x900,
            fields: ESMFixture.field("ENIT", EnchantmentFixture.enit(
                cost: 40, flags: 1, castingType: 1, delivery: 0, chargeTime: 0.5
            ))
        )
        return try ResolvedSpell(
            id: ResolvedFormID(plugin: "base.esm", objectID: 0x900),
            record: .staff(Enchantment(record: record, localized: false)),
            sourcePlugin: "base.esm", effects: [],
            cost: SpellCost.result(
                isManual: true,
                authoredCost: 40,
                total: 40,
                unresolvedEffects: 0
            )
        )
    }

    private func caster() -> FakeCasterRuntimePort {
        let caster = FakeCasterRuntimePort()
        let spellbook = FakeSpellbookRuntimePort()
        spellbook.stateResult = SpellbookState()
        caster.spellbook = spellbook
        host.fakeMagic.caster = caster
        let values = FakeActorValueRuntimePort()
        values.currentResult = ActorValues(repeating: 0)
        host.fakeActorValues.runtime = values
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.foe, subject: .generated
        )
        return caster
    }

    @Test func aStaffIsAnOptionOnlyWhileItsChargeCoversACast() throws {
        let caster = caster()
        let staff = try Self.staff()
        caster.heldStaffResult = (spell: staff, charge: 40)
        #expect(adapter.castingFacts(of: Self.foe)?.spells.isEmpty == true)

        caster.heldStaffResult = (spell: staff, charge: 41)
        let option = try #require(adapter.castingFacts(of: Self.foe)?.spells.first)
        #expect(option.option.spell == staff.key)
        // The charge pays, so the magicka test sees no cost.
        #expect(option.option.cost == 0)
        #expect(option.fitsHand)
    }

    @Test func aHeldStaffCastsWithoutBeingReadied() throws {
        let caster = caster()
        let staff = try Self.staff()
        caster.heldStaffResult = (spell: staff, charge: 100)
        caster.beginResult = .charging(spell: staff.key, chargeTime: 0.5)
        #expect(adapter.beginCast(staff.key, by: Self.foe))
        #expect(caster.beginCalls.count == 1)
    }

    /// The line of fire of a spell follows the projectile it would launch.
    @Test func aSpellsLaunchIsReadForItsLineOfFire() throws {
        let caster = caster()
        let staff = try Self.staff()
        #expect(CombatWorldAdapter(game: CombatHost())
            .spellLaunch(of: staff.key, by: Self.foe) == nil)
        caster.heldStaffResult = (spell: staff, charge: 100)
        let launch = SpellLaunch(
            origin: SIMD3(1, 2, 3), profile: ProjectileProfile(speed: 1000, gravityFactor: 0),
            blastRadius: 330
        )
        host.fakeMagicWorld.spellLaunchResult = launch
        #expect(adapter.spellLaunch(of: staff.key, by: Self.foe) == launch)
        #expect(host.fakeMagicWorld.spellLaunchCalls.map(\.spell) == [staff.key])
        #expect(host.fakeMagicWorld.spellLaunchCalls.map(\.caster) == [Self.foe])
    }
}
