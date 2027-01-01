// A staff casts its enchantment through the hand loop, pays from its charge rather than
// magicka, and is refused once the charge is below one use.

import Foundation
@testable import OpenSkyActors
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
private final class FakeStaffs: StaffCharging {
    var spell: ResolvedSpell?
    var charge: Float = 0
    var hand = SpellHand.right

    func staffSpell(in asked: SpellHand, of _: ActorValueHolder) -> ResolvedSpell? {
        asked == hand ? spell : nil
    }

    func staffCharge(of _: ResolvedSpell, on _: ActorValueHolder) -> Float {
        charge
    }

    func spendStaffCharge(_ amount: Float, of _: ResolvedSpell, on _: ActorValueHolder) {
        charge -= amount
    }

    func returnStaffCharge(_ amount: Float, of _: ResolvedSpell, on _: ActorValueHolder) {
        charge += amount
    }
}

@MainActor
struct CasterRuntimeStaffTests {
    /// The fixture's healing spell recast as a staff enchantment with the same effects.
    private static func staffSpell(from spell: ResolvedSpell, manual: Bool? = nil) throws
        -> ResolvedSpell
    {
        let record = try MagicEffectFixture.record(
            type: "ENCH",
            fields: ESMFixture.field("ENIT", EnchantmentFixture.enit(
                cost: 40, flags: 1, castingType: 1, delivery: 0, chargeTime: 0.5
            ))
        )
        return try ResolvedSpell(
            id: spell.id, record: .staff(Enchantment(record: record, localized: false)),
            sourcePlugin: spell.sourcePlugin, effects: spell.effects,
            cost: manual.map {
                SpellCost.result(
                    isManual: $0, authoredCost: 40, total: 40, unresolvedEffects: 0
                )
            } ?? spell.cost
        )
    }

    private struct StaffRig {
        let runtime: CasterRuntime
        let staffs: FakeStaffs
        let values: ActorValueRuntime
    }

    /// A runtime with no readied spell and a charged staff in the right hand.
    private static func staffRuntime() throws -> StaffRig {
        let store = WorldStateStore()
        let (spellbook, _) = try SpellbookFixture.runtime(store: store)
        let values = SpellbookFixture.values(store: store)
        let runtime = CasterRuntime(spellbook: spellbook, values: values, world: FakeCasterWorld())
        let healing = try #require(spellbook.record(
            SpellbookFixture.key(SpellbookFixture.Spell.fastHealing)
        ))
        let staffs = FakeStaffs()
        staffs.spell = try Self.staffSpell(from: healing)
        staffs.charge = 1000
        runtime.staffs = staffs
        return StaffRig(runtime: runtime, staffs: staffs, values: values)
    }

    @Test func theAttackButtonCastsAStaffWithNoReadiedSpell() throws {
        let rig = try Self.staffRuntime()
        let (runtime, staffs) = (rig.runtime, rig.staffs)
        runtime.acceptFrame(CastingIntent(rightHeld: true, deltaTime: 0.5), on: .player)
        runtime.acceptFrame(CastingIntent(rightHeld: false, deltaTime: 1 / 60), on: .player)
        #expect(staffs.charge < 1000)
    }

    @Test func theBlockButtonCastsAStaffInTheLeftHand() throws {
        let rig = try Self.staffRuntime()
        rig.staffs.hand = .left
        rig.runtime.acceptFrame(CastingIntent(leftHeld: true, deltaTime: 0.5), on: .player)
        rig.runtime.acceptFrame(CastingIntent(leftHeld: false, deltaTime: 1 / 60), on: .player)
        #expect(rig.staffs.charge < 1000)
    }

    @Test func aStaffCastSpendsChargeNotMagicka() throws {
        let rig = try Self.staffRuntime()
        let (runtime, staffs, values) = (rig.runtime, rig.staffs, rig.values)

        #expect(runtime.begin(.right, on: .player).failure == nil)
        runtime.advance(delta: 0.5, on: .player)
        #expect(runtime.release(.right, on: .player).isCast)

        #expect(values.current(of: .player).magicka == 100)
        #expect(staffs.charge < 1000)

        staffs.charge = 0
        let refused = runtime.begin(.right, on: .player).failure
        guard case .staffOutOfCharge? = refused else {
            Issue.record("expected an empty staff to refuse, got \(String(describing: refused))")
            return
        }
    }

    /// The charge is paid evenly, and an early release gives the paid part back.
    @Test func aBrokenOffStaffCastGivesItsChargeBack() throws {
        let rig = try Self.staffRuntime()
        rig.runtime.begin(.right, on: .player)
        rig.runtime.advance(delta: 0.25, on: .player)
        #expect(rig.staffs.charge < 1000)
        rig.runtime.release(.right, on: .player)
        #expect(abs(rig.staffs.charge - 1000) < 0.01)
    }

    @Test func anNPCsStaffSpendsItsChargeAndAnEmptyOneDoesNotFire() throws {
        let rig = try Self.staffRuntime()
        let (runtime, staffs) = (rig.runtime, rig.staffs)
        let npc = ActorValueHolder(
            key: .plugin(name: "base.esm", objectID: 0x800), subject: .generated
        )
        #expect(runtime.heldStaff(of: npc, in: .right)?.charge == 1000)
        let cost = try Float(#require(runtime.heldStaff(of: npc, in: .right)).spell.cost.cost)

        #expect(runtime.begin(.right, on: npc).failure == nil)
        runtime.advance(delta: 0.5, on: npc)
        #expect(runtime.release(.right, on: npc).isCast)
        #expect(staffs.charge == 1000 - cost)

        staffs.charge = 0
        guard case .staffOutOfCharge? = runtime.begin(.right, on: npc).failure else {
            Issue.record("expected an NPC's empty staff to refuse")
            return
        }
    }

    /// Skill lowers an auto-calculated staff cost, but a manual cost stays as authored.
    @Test func skillLeavesAManualStaffCostAlone() throws {
        let store = WorldStateStore()
        let (spellbook, _) = try SpellbookFixture.runtime(store: store)
        let values = SpellbookFixture.values(store: store)
        let runtime = CasterRuntime(spellbook: spellbook, values: values, world: FakeCasterWorld())
        let bolt = try #require(spellbook.record(
            SpellbookFixture.key(SpellbookFixture.Spell.firebolt)
        ))
        let skill = try #require(bolt.magicSkill)
        let auto = try Self.staffSpell(from: bolt, manual: false)
        let manual = try Self.staffSpell(from: bolt, manual: true)
        values.setBase(at: skill, to: 0, on: .player)
        let unskilled = runtime.cost(of: auto, caster: .player)
        values.setBase(at: skill, to: 100, on: .player)
        let skilled = runtime.cost(of: auto, caster: .player)
        let manualCost = runtime.cost(of: manual, caster: .player)
        let npc = ActorValueHolder(
            key: .plugin(name: "base.esm", objectID: 0x800), subject: .generated
        )
        values.setBase(at: skill, to: 0, on: npc)
        #expect(runtime.cost(of: auto, caster: npc) == unskilled / 2)
        #expect(runtime.cost(of: manual, caster: npc) == 40)
        #expect(skilled < unskilled)
        #expect(manualCost == 40)
    }
}
