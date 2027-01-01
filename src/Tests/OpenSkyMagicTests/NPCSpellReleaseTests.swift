// An NPC's fire-and-forget release waits for its hand's spell-fire event, with no time-out.

import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import Testing

@MainActor
struct NPCSpellReleaseTests {
    private static let mage = ReferenceKey.plugin(name: "base.esm", objectID: 0x0910)
    private static let holder = ActorValueHolder(
        key: mage, subject: .actor(base: FormID(0x0F02)), cell: nil
    )

    /// A coordinator whose NPC holds `Spell.fastHealing` ready in the right hand.
    private static func readied() throws -> (MagicCoordinator, CasterRuntime) {
        let world = FakeMagicWorld()
        world.holders[mage] = holder
        let coordinator = try MagicCoordinatorTests.castingWired(world)
        let caster = try #require(coordinator.caster)
        let spell = SpellbookFixture.key(SpellbookFixture.Spell.fastHealing)
        _ = caster.spellbook.learn(spell, on: holder)
        try caster.spellbook.equip(spell, in: .right, on: holder)
        _ = caster.begin(.right, on: holder)
        coordinator.shoutVoice.hearNPCGraphEvent("BeginCastRight", from: mage)
        step(coordinator, seconds: 0.6)
        #expect(caster.phase(of: .right, on: mage) == .ready)
        return (coordinator, caster)
    }

    @discardableResult
    private static func step(_ coordinator: MagicCoordinator, seconds: Float) -> [MagicCommand] {
        coordinator.frameStep.advanceCasting(
            CastingIntent(deltaTime: seconds), isPlayerControlled: false
        )
    }

    @Test func theSpellLeavesOnTheHandsSpellFireEvent() throws {
        let (coordinator, caster) = try Self.readied()
        #expect(coordinator.releaseNPCSpell(.right, by: Self.mage))
        Self.step(coordinator, seconds: 0.1)
        #expect(caster.phase(of: .right, on: Self.mage) == .ready)
        coordinator.shoutVoice.hearNPCGraphEvent("MLh_SpellFire_Event", from: Self.mage)
        Self.step(coordinator, seconds: 0.1)
        #expect(caster.phase(of: .right, on: Self.mage) == .ready)
        coordinator.shoutVoice.hearNPCGraphEvent("mrh_spellfire_event", from: Self.mage)
        Self.step(coordinator, seconds: 0.01)
        #expect(caster.phase(of: .right, on: Self.mage) == .idle)
    }

    @Test func theWaitHasNoTimeOut() throws {
        let (coordinator, caster) = try Self.readied()
        coordinator.releaseNPCSpell(.right, by: Self.mage)
        Self.step(coordinator, seconds: 30)
        #expect(caster.phase(of: .right, on: Self.mage) == .ready)
    }

    /// A swim sends the event too, and no stagger runs then.
    @Test func theGraphsInterruptEndsTheCast() throws {
        let (coordinator, caster) = try Self.readied()
        coordinator.shoutVoice.hearNPCGraphEvent("InterruptCast", from: Self.mage)
        #expect(caster.phase(of: .right, on: Self.mage) == .idle)
    }

    /// While the release waits, the graph's `bWantCastRight` goes false so it throws.
    @Test func theWaitClearsTheWantCastFlag() throws {
        let (coordinator, _) = try Self.readied()
        coordinator.releaseNPCSpell(.right, by: Self.mage)
        let flags = Self.step(coordinator, seconds: 0.01).compactMap { command in
            if case let .actorGraphFlag(name, value, actor) = command, actor == Self.mage {
                return (name, value)
            }
            return nil
        }
        #expect(flags.contains { $0 == ("bWantCastRight", false) })
    }

    @Test func thePlayerIsNotAnNPC() throws {
        let (coordinator, _) = try Self.readied()
        #expect(!coordinator.releaseNPCSpell(.right, by: .player))
    }
}
