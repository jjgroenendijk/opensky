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

    private func session(
        breathSeconds: Float? = nil
    ) throws -> (MagicCoordinator, FakeMagicWorld) {
        let world = FakeMagicWorld()
        world.holders[Self.dragon] = ActorValueHolder(
            key: Self.dragon, subject: .actor(base: FormID(0x0F01)), cell: nil
        )
        let file = try breathSeconds.map { try ShoutPluginFixture.breath(seconds: $0) }
            ?? ShoutPluginFixture.plugin()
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

    /// 0.5 s, and how long one word or two words are held.
    @Test func aFighterCountsOnALongerReleaseForMoreWords() throws {
        let voice = try session().0.shoutVoice
        let first = voice.npcReleaseSeconds(of: spell(ShoutPluginFixture.Form.spell1))
        #expect(abs(first - 0.7) < 1e-5)
        let second = voice.npcReleaseSeconds(of: spell(ShoutPluginFixture.Form.spell2))
        #expect(abs(second - 1.4) < 1e-5)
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

        voice.hearNPCGraphEvent("BeginCastVoice", from: Self.dragon)
        var commands = voice.advanceNPCShouts(delta: 0.5) { _ in nil }
        #expect(commands.contains(.voiceAction(.start, actor: Self.dragon)))
        #expect(commands.contains { command in
            guard case let .equipShout(_, actor) = command else { return false }
            return actor == Self.dragon
        })
        #expect(commands.contains(
            .actorGraphFlag(NPCVoiceGraphNames.wantCastVoice, value: true, actor: Self.dragon)
        ))
        #expect(commands.contains(.voicePowerLine("VPSL", actor: Self.dragon)))
        commands = voice.advanceNPCShouts(delta: 0.5) { _ in nil }
        #expect(commands.contains(.voicePowerLine("VPES", actor: Self.dragon)))
        #expect(commands.contains(.voiceAction(.release, actor: Self.dragon)))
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

        voice.hearNPCGraphEvent("BeginCastVoice", from: Self.dragon)
        var commands = voice.advanceNPCShouts(delta: 1) { _ in nil }
        voice.hearNPCGraphEvent("Voice_SpellFire_Event", from: Self.dragon)
        commands += voice.advanceNPCShouts(delta: 0.1) { _ in nil }
        #expect(commands.contains(.voicePowerLine("VPSL", actor: Self.dragon)))
        #expect(commands.contains(
            .actorGraphFlag(NPCVoiceGraphNames.wantCastVoice, value: false, actor: Self.dragon)
        ))
        #expect(world.spellCasts.isEmpty)
        #expect(voice.npcShout(word, by: holder), "the voice never had to recover")
    }

    /// A body that cannot perform the release loses the spell, and its voice is free.
    @Test func aFailedReleaseBreaksTheShoutOff() throws {
        let (coordinator, world) = try session()
        let voice = coordinator.shoutVoice
        let holder = try #require(world.holders[Self.dragon])
        let word = spell(ShoutPluginFixture.Form.spell2)
        #expect(voice.npcShout(word, by: holder))
        voice.voiceReleaseFailed(of: Self.dragon)
        let commands = voice.advanceNPCShouts(delta: 0.1) { _ in nil }
        #expect(commands.contains(.voiceAction(.interrupt, actor: Self.dragon)))
        #expect(commands.contains(
            .actorGraphFlag(NPCVoiceGraphNames.wantCastVoice, value: false, actor: Self.dragon)
        ))
        #expect(world.spellCasts.isEmpty)
        #expect(voice.npcShout(word, by: holder))
    }

    @Test func theGraphBreaksOffAShoutInItsWords() throws {
        let (coordinator, world) = try session()
        let voice = coordinator.shoutVoice
        let holder = try #require(world.holders[Self.dragon])
        #expect(voice.npcShout(spell(ShoutPluginFixture.Form.spell2), by: holder))
        voice.hearNPCGraphEvent("InterruptCast", from: Self.dragon)
        let commands = voice.advanceNPCShouts(delta: 0.1) { _ in nil }
        #expect(commands.contains(.voiceAction(.interrupt, actor: Self.dragon)))
        #expect(voice.npcVoiceCast(of: Self.dragon) == nil)
    }

    /// Both words share the spell, so the shout has two words. The breath applies again
    /// every 0.25 s, and the end of its cast time stops the graph's shout.
    @Test func aConcentrationShoutBreathesForItsCastTime() throws {
        let (coordinator, world) = try session(breathSeconds: 1)
        let voice = coordinator.shoutVoice
        let holder = try #require(world.holders[Self.dragon])
        let deliveries = { coordinator.caster?.tally.deliveryCounts.values.reduce(0, +) ?? 0 }
        #expect(voice.npcShout(spell(ShoutPluginFixture.Form.spell1), by: holder))
        #expect(voice.npcVoiceCast(of: Self.dragon)?.words == 2)
        voice.hearNPCGraphEvent("BeginCastVoice", from: Self.dragon)
        _ = voice.advanceNPCShouts(delta: 1) { _ in true }
        voice.hearNPCGraphEvent("Voice_SpellFire_Event", from: Self.dragon)
        _ = voice.advanceNPCShouts(delta: 0.1) { _ in true }
        #expect(voice.npcVoiceCast(of: Self.dragon)?.breathSeconds == 0)
        #expect(voice.breathingVoices.map(\.caster) == [Self.dragon])
        #expect(voice.breathingVoices.first?.payload.caster == Self.dragon)
        #expect(deliveries() == 1)

        var commands: [MagicCommand] = []
        for _ in 0 ..< 3 {
            commands += voice.advanceNPCShouts(delta: 0.25) { _ in true }
        }
        #expect(deliveries() == 4)
        let stop = MagicCommand.voiceAction(.interrupt, actor: Self.dragon)
        #expect(!commands.contains(stop))
        commands = voice.advanceNPCShouts(delta: 0.25) { _ in true }
        #expect(commands.contains(stop))
        #expect(voice.breathingVoices.isEmpty)
        #expect(voice.npcVoiceCast(of: Self.dragon)?.breathSeconds == nil)
        _ = voice.advanceNPCShouts(delta: 0.1) { _ in false }
        #expect(voice.npcVoiceCast(of: Self.dragon)?.words == 0)
    }

    @Test func anInterruptEndsABreath() throws {
        let (coordinator, world) = try session(breathSeconds: 0)
        let voice = coordinator.shoutVoice
        let holder = try #require(world.holders[Self.dragon])
        #expect(voice.npcShout(spell(ShoutPluginFixture.Form.spell1), by: holder))
        voice.hearNPCGraphEvent("BeginCastVoice", from: Self.dragon)
        _ = voice.advanceNPCShouts(delta: 1) { _ in true }
        voice.hearNPCGraphEvent("Voice_SpellFire_Event", from: Self.dragon)
        _ = voice.advanceNPCShouts(delta: 0.1) { _ in true }
        _ = voice.advanceNPCShouts(delta: 5) { _ in true }
        #expect(voice.npcVoiceCast(of: Self.dragon)?.breathSeconds == 5, "0 sets no limit")
        #expect(voice.packageShoutTarget(of: Self.dragon) == nil, "no package started it")
        #expect(voice.interruptVoice(of: Self.dragon))
        #expect(voice.npcVoiceCast(of: Self.dragon)?.breathSeconds == nil)
    }

    /// The package waits for the spell and a free voice, and hears it once.
    @Test func aPackageShoutIsSpokenOnce() throws {
        let (coordinator, world) = try session()
        let voice = coordinator.shoutVoice
        let holder = try #require(world.holders[Self.dragon])
        #expect(voice.packageShout(of: Self.dragon) == nil)
        let shout = spell(ShoutPluginFixture.Form.spell2)
        #expect(voice.startPackageShout(
            shout, at: .player, by: holder, justHeadtracks: false
        ))
        #expect(!voice.startPackageShout(
            shout, at: Self.dragon, by: holder, justHeadtracks: false
        ))
        #expect(voice.packageShoutTarget(of: Self.dragon) == .player)
        voice.hearNPCGraphEvent("BeginCastVoice", from: Self.dragon)
        _ = voice.advanceNPCShouts(delta: 0.95) { _ in nil }
        #expect(voice.packageShout(of: Self.dragon) == .waiting)
        voice.hearNPCGraphEvent("Voice_SpellFire_Event", from: Self.dragon)
        _ = voice.advanceNPCShouts(delta: 0.1) { _ in true }
        #expect(voice.packageShout(of: Self.dragon) == .waiting, "the voice still shouts")
        _ = voice.advanceNPCShouts(delta: 0.1) { _ in false }
        #expect(voice.packageShout(of: Self.dragon) == .spoken)
        #expect(voice.packageShout(of: Self.dragon) == nil)
        #expect(voice.packageShoutTarget(of: Self.dragon) == nil)
    }

    /// The package starts again more than 4 s after it lost the shout. The busy voice counts,
    /// for at most 2 s, when the actor only turns its head.
    @Test(arguments: [(false, 8), (true, 4)])
    func aLostPackageShoutIsForgotten(justHeadtracks: Bool, quietHalves: Int) throws {
        let (coordinator, world) = try session()
        let voice = coordinator.shoutVoice
        let holder = try #require(world.holders[Self.dragon])
        #expect(voice.startPackageShout(
            spell(ShoutPluginFixture.Form.spell2), at: .player, by: holder,
            justHeadtracks: justHeadtracks
        ))
        for _ in 0 ..< 6 {
            _ = voice.advanceNPCShouts(delta: 0.5) { _ in nil }
            #expect(voice.packageShout(of: Self.dragon) == .waiting)
        }
        voice.voiceReleaseFailed(of: Self.dragon)
        for _ in 0 ..< quietHalves {
            _ = voice.advanceNPCShouts(delta: 0.5) { _ in nil }
            #expect(voice.packageShout(of: Self.dragon) == .waiting)
        }
        _ = voice.advanceNPCShouts(delta: 0.5) { _ in nil }
        #expect(voice.packageShout(of: Self.dragon) == nil)
    }

    @Test func aSpellNoShoutNamesStartsNothing() throws {
        let (coordinator, world) = try session()
        let holder = try #require(world.holders[Self.dragon])
        #expect(!coordinator.shoutVoice.npcShout(spell(0x0999), by: holder))
        coordinator.shoutVoice.hearNPCGraphEvent("Voice_SpellFire_Event", from: Self.dragon)
        #expect(coordinator.shoutVoice.npcVoiceCast(of: Self.dragon) == nil)
    }
}
