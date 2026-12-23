// An NPC's shout as a voice cast: the graph flag starts it, the voice power lines play,
// the graph's spell-fire event casts the word's spell, and the recovery starts.
// Records are `ShoutPluginFixture`'s two-word shout.

import Foundation
import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
import OpenSkyMagicInterface
import Testing

@MainActor
struct NPCShoutTests {
    private static let plugin = "Base.esm"
    private static let dragon = ReferenceKey.plugin(name: "base.esm", objectID: 0x0F10)

    private func session() throws -> (MagicCoordinator, FakeMagicWorld) {
        let world = FakeMagicWorld()
        world.holders[Self.dragon] = ActorValueHolder(
            key: Self.dragon, subject: .actor(base: FormID(0x0F01)), cell: nil
        )
        let file = try ShoutPluginFixture.plugin()
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(Self.plugin, file)]),
            pluginName: Self.plugin,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime().0, values: FixedActorValues(),
            spellPluginName: Self.plugin, baselines: nil
        )
        data.shouts = ShoutStore(plugins: [(Self.plugin, file)])
        return (MagicCoordinator(world: world, data: data), world)
    }

    private func spell(_ id: UInt32) -> ReferenceKey {
        .plugin(name: Self.plugin.lowercased(), objectID: id)
    }

    /// Without spell baselines no spell list can name a shout.
    @Test func anNPCWithoutBaselinesHasNoShouts() throws {
        let (coordinator, world) = try session()
        let holder = try #require(world.holders[Self.dragon])
        #expect(coordinator.shoutVoice.npcShouts(of: holder).isEmpty)
    }

    /// The second word: start and end lines, the spell on the event, and its 45 s recovery.
    @Test func aTwoWordShoutSpeaksBothLinesAndFiresOnTheEvent() throws {
        let (coordinator, world) = try session()
        let voice = coordinator.shoutVoice
        let holder = try #require(world.holders[Self.dragon])
        let word = spell(ShoutPluginFixture.Form.spell2)
        #expect(voice.npcShout(word, by: holder))
        #expect(!voice.npcShout(word, by: holder), "one voice cast at a time")
        #expect(voice.npcVoiceCast(of: Self.dragon)?.words == 2)
        #expect(voice.variation(of: Self.dragon) == 1)

        var commands = voice.advanceNPCShouts(delta: 0.5) { _ in nil }
        #expect(commands.contains(
            .actorGraphFlag(NPCVoiceGraphNames.wantCastVoice, value: true, actor: Self.dragon)
        ))
        #expect(commands.contains(.voicePowerLine("VPSL", actor: Self.dragon)))
        commands = voice.advanceNPCShouts(delta: 0.5) { _ in nil }
        #expect(commands.contains(.voicePowerLine("VPES", actor: Self.dragon)))
        #expect(world.spellCasts.isEmpty)

        voice.hearNPCGraphEvent("Voice_Spellfire_Event", from: Self.dragon)
        commands = voice.advanceNPCShouts(delta: 0.1) { _ in nil }
        #expect(commands.contains(
            .actorGraphFlag(NPCVoiceGraphNames.wantCastVoice, value: false, actor: Self.dragon)
        ))
        #expect(world.spellCasts == [word])
        let readout = try #require(voice.npcVoiceCast(of: Self.dragon))
        #expect(readout.spell == nil)
        #expect(abs(readout.recoverySeconds - 45) < 0.001)
        #expect(!voice.npcShout(word, by: holder), "the voice recovers")

        _ = voice.advanceNPCShouts(delta: 46) { _ in nil }
        let after = try #require(voice.npcVoiceCast(of: Self.dragon))
        #expect(after.recoverySeconds == 0 && after.words == 0)
        #expect(after.lines == ["VPSL", "VPES"])
        #expect(voice.npcShout(word, by: holder))
    }

    /// The words are still said, but the spell is lost and no recovery starts.
    @Test func anInterruptedShoutEndsWithoutItsSpell() throws {
        let (coordinator, world) = try session()
        let voice = coordinator.shoutVoice
        let holder = try #require(world.holders[Self.dragon])
        #expect(!voice.interruptVoice(of: Self.dragon), "no voice cast runs")
        let word = spell(ShoutPluginFixture.Form.spell2)
        #expect(voice.npcShout(word, by: holder))
        #expect(voice.interruptVoice(of: Self.dragon))
        #expect(!voice.interruptVoice(of: Self.dragon), "nothing is left to lose")
        #expect(voice.npcVoiceCast(of: Self.dragon)?.spell == nil)
        #expect(voice.variation(of: Self.dragon) == nil)

        voice.hearNPCGraphEvent("Voice_SpellFire_Event", from: Self.dragon)
        let commands = voice.advanceNPCShouts(delta: 1) { _ in nil }
        #expect(commands.contains(.voicePowerLine("VPSL", actor: Self.dragon)))
        #expect(commands.contains(
            .actorGraphFlag(NPCVoiceGraphNames.wantCastVoice, value: false, actor: Self.dragon)
        ))
        #expect(world.spellCasts.isEmpty)
        #expect(voice.npcShout(word, by: holder), "the voice never had to recover")
    }

    @Test func aSpellNoShoutNamesStartsNothing() throws {
        let (coordinator, world) = try session()
        let holder = try #require(world.holders[Self.dragon])
        #expect(!coordinator.shoutVoice.npcShout(spell(0x0999), by: holder))
        coordinator.shoutVoice.hearNPCGraphEvent("Voice_SpellFire_Event", from: Self.dragon)
        #expect(coordinator.shoutVoice.npcVoiceCast(of: Self.dragon) == nil)
    }
}
