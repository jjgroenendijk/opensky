// The magic of an NPC fighter over the session's ports: its caster, its voice, its race, and
// the calls that cast (docs/skyrim/combat/npc-casting.md).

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
struct CombatMagicAdapterTests {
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
        caster.phaseResult = .idle
        let spellbook = FakeSpellbookRuntimePort()
        spellbook.stateResult = SpellbookState()
        caster.spellbook = spellbook
        host.fakeMagic.caster = caster
        let values = FakeActorValueRuntimePort()
        values.currentResult = ActorValues(repeating: 0)
        values.maximumsResult = ActorValues(repeating: 100)
        host.fakeActorValues.runtime = values
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.foe, subject: .generated
        )
        return caster
    }

    @Test func theCasterReadsItsHandsAndItsStaffs() throws {
        let caster = caster()
        let magic: any CombatMagicPort = adapter.magic
        caster.phaseResult = .charging
        host.fakeMagic.npcSources.staffChargesResult = [.left: 40]
        host.fakeMagic.reanimatedActors = [Self.foe]
        host.fakeActorValues.gainPerSecondResult = 1.5
        let read = try #require(magic.caster(of: Self.foe))
        #expect(read.phases == [.left: .charging, .right: .charging])
        #expect(read.readied.isEmpty)
        #expect(read.staffCharge == [.left: 40])
        #expect(read.isReanimated)
        #expect(read.magickaRegeneration == 1.5)
        #expect(read.voice == CombatVoice())
    }

    /// The conditions of an effect record are asked about any object, or about none.
    @Test func effectConditionsAreAskedAboutAnyObject() {
        let magic: any CombatMagicPort = adapter.magic
        #expect(!magic.holds(ConditionList(), subject: nil, target: .player))
        host.fakeMagic.npcSources.holdsConditionsSubjectTargetResult = true
        #expect(magic.holds(ConditionList(), subject: Self.foe, target: nil))
        #expect(host.fakeMagic.npcSources.holdsConditionsSubjectTargetCalls.map(\.subject)
            == [nil, Self.foe])
    }

    @Test func aShoutUnderWayHoldsTheVoice() throws {
        _ = caster()
        let magic: any CombatMagicPort = adapter.magic
        host.fakeMagic.shoutVoice.npcVoiceCastResult = NPCVoiceCastReadout(
            spell: .generated(9), words: 1, seconds: 0.2, recoverySeconds: 0
        )
        let voice = try #require(magic.caster(of: Self.foe)).voice
        #expect(voice.isCasting)
        #expect(voice.holdsSpell)
        host.fakeMagic.shoutVoice.npcVoiceCastResult = NPCVoiceCastReadout(
            spell: nil, words: 1, seconds: 2, recoverySeconds: 12
        )
        let after = try #require(magic.caster(of: Self.foe)).voice
        #expect(!after.isCasting)
        #expect(after.recovery == 12)
    }

    @Test func theReadsAskTheMagicPort() {
        _ = caster()
        let magic: any CombatMagicPort = adapter.magic
        host.fakeMagic.npcSources.isRunningResult = true
        host.fakeActorValues.runtime?.fractionResult = 0.4
        host.fakeAiWorld.combatIsDarkResult = true
        #expect(magic.isRunning(.generated(9), on: Self.foe))
        #expect(magic.share(of: 25, of: Self.foe) == 0.4)
        #expect(magic.isDark(for: Self.foe))
        #expect(magic.magicSources(of: Self.foe, heldOnly: true).isEmpty)
        #expect(host.fakeMagic.npcSources.sourcesCalls.map(\.heldOnly) == [true])
        host.fakeMagic.shoutVoice.npcReleaseSecondsResult = 1.4
        let aim = magic.shoutAim(of: Self.foe, with: .generated(9))
        #expect(aim.releaseSeconds == 1.4)
        #expect(!aim.alignsWithNode && !aim.tracksHead && aim.headingMaximum.isNaN)
    }

    @Test func aDualCastStartsBothHands() {
        let caster = caster()
        let magic: any CombatMagicPort = adapter.magic
        caster.beginResult = .charging(spell: .generated(9), chargeTime: 0.5)
        caster.beginDualResult = .charging(spell: .generated(9), chargeTime: 0.5)
        #expect(magic.begin(in: .left, dual: false, by: Self.foe))
        #expect(caster.beginCalls.count == 1)
        #expect(magic.begin(in: .left, dual: true, by: Self.foe))
        #expect(caster.beginDualCalls.count == 1)
        magic.stop(in: .left, by: Self.foe)
        #expect(caster.cancelCalls.count == 1)
    }

    @Test func aReleaseAShoutAndADrinkReachTheirPorts() {
        _ = caster()
        let magic: any CombatMagicPort = adapter.magic
        host.fakeMagic.releaseNPCSpellResult = true
        host.fakeMagic.shoutVoice.npcShoutResult = true
        host.fakeMagic.itemUse.feedResult = true
        #expect(magic.release(in: .right, by: Self.foe))
        #expect(host.fakeMagic.releaseNPCSpellCalls.map(\.hand) == [.right])
        #expect(magic.shout(.generated(9), by: Self.foe))
        #expect(magic.drink(FormID(0x71), by: Self.foe))
        #expect(host.fakeMagic.itemUse.feedCalls.count == 1)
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
