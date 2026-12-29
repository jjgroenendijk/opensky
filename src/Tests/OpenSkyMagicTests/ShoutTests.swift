// The player's shout: the hold picks the words, the graph's event fires the spell, and
// the word's recovery time starts the cooldown. Records are `ShoutPluginFixture`'s
// two-word shout.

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
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import Testing

@MainActor
struct ShoutTests {
    private static let plugin = "Base.esm"
    private static let fire = ShoutGraphNames.spellFire
    private static let frame: Float = 1.0 / 60

    @MainActor
    struct Session {
        let coordinator: MagicCoordinator
        let world: FakeMagicWorld
        let shout: ReferenceKey
        /// Frames of the key held, then one released frame, then the graph's event.
        mutating func shout(holding seconds: Float, fire: Bool = true) -> [MagicCommand] {
            var commands: [MagicCommand] = []
            var held: Float = 0
            repeat {
                commands += coordinator.shoutVoice.advanceShout(
                    held: true, delta: ShoutTests.frame,
                    events: held == 0 ? [ShoutGraphNames.begin] : [], isPlayerControlled: true
                )
                held += ShoutTests.frame
            } while held < seconds
            commands += coordinator.shoutVoice.advanceShout(
                held: false, delta: ShoutTests.frame, events: [], isPlayerControlled: true
            )
            commands += coordinator.shoutVoice.advanceShout(
                held: false, delta: ShoutTests.frame, events: fire ? [ShoutTests.fire] : [],
                isPlayerControlled: true
            )
            return commands
        }
    }

    func session(allowed: Bool = true) throws -> Session {
        let world = FakeMagicWorld()
        world.perkValues[.modShoutOK] = allowed ? 1 : 0
        let data = try sessionData()
        let coordinator = MagicCoordinator(world: world, data: data)
        let shout = try #require(coordinator.shouts.keys.first)
        coordinator.shoutReadout.learnShout(shout)
        coordinator.shoutReadout.equipShout(shout)
        return Session(coordinator: coordinator, world: world, shout: shout)
    }

    private func sessionData(souls: Float? = nil) throws -> MagicSessionData {
        let file = try ShoutPluginFixture.plugin()
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(indexedValue: souls),
            store: MagicEffectStore(plugins: [(Self.plugin, file)]),
            pluginName: Self.plugin,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime().0, values: FixedActorValues(),
            spellPluginName: Self.plugin, baselines: nil
        )
        data.shouts = ShoutStore(plugins: [(Self.plugin, file)])
        return data
    }

    private func spell(_ id: UInt32) -> ReferenceKey {
        .plugin(name: Self.plugin.lowercased(), objectID: id)
    }

    @Test func theHoldPicksTheWords() {
        let settings = ShoutSettings.vanilla
        #expect(ShoutCore.words(held: 0.1, unlocked: 3, settings: settings) == 1)
        #expect(ShoutCore.words(held: 0.5, unlocked: 3, settings: settings) == 2)
        #expect(ShoutCore.words(held: 1, unlocked: 3, settings: settings) == 3)
        #expect(ShoutCore.words(held: 1, unlocked: 2, settings: settings) == 2)
        #expect(ShoutCore.cooldown(recovery: 45, multiplier: 0.8) == 36)
    }

    /// A tap shouts the first word on `Voice_SpellFire_Event`, and its 20 s recovery starts.
    @Test func aTapShoutsOneWordOnTheGraphEvent() throws {
        var trial = try session()
        let commands = trial.shout(holding: Self.frame)
        #expect(commands == [
            .voiceAction(.start, actor: .player), .voiceAction(.release, actor: .player),
            .voicePowerLine(VoicePowerLine.startShort.subtype, actor: .player),
            .playerShouted(words: 1)
        ])
        #expect(trial.world.spellCasts == [spell(ShoutPluginFixture.Form.spell1)])
        #expect(trial.coordinator.shoutMachine.cooldownTotal == 20)
        let recovery = trial.coordinator.shoutVoice.npcVoiceCast(of: .player)?.recoverySeconds
        #expect(recovery == trial.coordinator.shoutMachine.cooldown, "the player's recovery")
    }

    /// A key let go early skips the wait, so every line is out before the shout fires.
    @Test func thePlayerSpeaksTheVoicePowerLines() throws {
        for (hold, lines) in [(Self.frame, ["VPSS"]), (Float(0.5), ["VPSL", "VPES"])] {
            var trial = try session()
            var commands = trial.shout(holding: hold)
            let last = try #require(commands.last)
            #expect(last == .playerShouted(words: lines.count))
            for _ in 0 ..< 60 {
                commands += trial.coordinator.shoutVoice.advanceShout(
                    held: false, delta: Self.frame, events: [], isPlayerControlled: true
                )
            }
            let spoken = commands.compactMap { command -> String? in
                guard case let .voicePowerLine(subtype, actor) = command, actor == .player
                else { return nil }
                return subtype.description
            }
            #expect(spoken == lines)
            #expect(trial.coordinator.shoutVoice.npcVoiceCast(of: .player)?.lines == lines)
        }
    }

    @Test func aSavedCooldownKeepsItsFullLength() throws {
        let trial = try session()
        trial.coordinator.shoutVoice.restoreShoutCooldown(5, of: 20)
        let readout = try #require(trial.coordinator.shoutVoice.npcVoiceCast(of: .player))
        #expect(readout.recoverySeconds == 5)
        #expect(readout.recoveryLength == 20)
        trial.coordinator.shoutVoice.restoreShoutCooldown(0, of: 20)
        #expect(trial.coordinator.shoutMachine.cooldownTotal == 0)
    }

    /// The fixture has two words, so a hold releases by itself at `fShoutTime2`.
    @Test func aFullHoldShoutsEveryUnlockedWord() throws {
        var trial = try session()
        _ = trial.shout(holding: 0.95)
        #expect(trial.world.spellCasts == [spell(ShoutPluginFixture.Form.spell2)])
        #expect(trial.coordinator.shoutState.lastShout == .shouted(
            shout: "Fire Breath",
            words: 2,
            cooldown: 45
        ))
        #expect(trial.coordinator.journalStat("Times Shouted") == 1)
    }

    @Test func theGraphHearsTheWishOnlyWhileInhaling() throws {
        let trial = try session()
        _ = trial.coordinator.shoutVoice.advanceShout(
            held: true, delta: Self.frame, events: [ShoutGraphNames.begin], isPlayerControlled: true
        )
        #expect(trial.coordinator.shoutMachine.wantsVoice)
        _ = trial.coordinator.shoutVoice.advanceShout(
            held: false, delta: Self.frame, events: [], isPlayerControlled: true
        )
        #expect(!trial.coordinator.shoutMachine.wantsVoice)
    }

    @Test func anInterruptedShoutFiresNothingAndStartsNoCooldown() throws {
        var trial = try session()
        let voice = trial.coordinator.shoutVoice
        #expect(!voice.interruptVoice(of: .player))
        _ = voice.advanceShout(
            held: true, delta: Self.frame, events: [], isPlayerControlled: true
        )
        #expect(voice.interruptVoice(of: .player))
        for events in [[], [Self.fire]] {
            _ = voice.advanceShout(
                held: false, delta: Self.frame, events: events, isPlayerControlled: true
            )
        }
        #expect(trial.world.spellCasts.isEmpty)
        #expect(trial.coordinator.shoutMachine.isIdle)
        #expect(trial.coordinator.shoutMachine.cooldown == 0)
        _ = trial.shout(holding: Self.frame)
        #expect(trial.world.spellCasts.count == 1)
    }

    @Test func theCooldownRefusesTheNextShout() throws {
        var trial = try session()
        _ = trial.shout(holding: Self.frame)
        _ = trial.shout(holding: Self.frame)
        guard case .refused(.recovering) = trial.coordinator.shoutState.lastShout else {
            Issue
                .record(
                    "expected a recovering refusal, got \(trial.coordinator.shoutState.lastShout)"
                )
            return
        }
    }

    /// Entry point 82 on a base of 0: without `AllowShoutingPerk` nothing happens.
    @Test func modShoutOKGatesTheShout() throws {
        var trial = try session(allowed: false)
        let commands = trial.shout(holding: Self.frame)
        #expect(commands.isEmpty)
        #expect(trial.coordinator.shoutState.lastShout == .refused(.notAllowed))
    }

    /// Only the graph's event fires the spell; without it the timeout ends the shout.
    @Test func withoutTheGraphEventTheShoutIsLostAtTheTimeout() throws {
        var trial = try session()
        _ = trial.shout(holding: Self.frame, fire: false)
        #expect(!trial.coordinator.shoutMachine.isIdle)
        _ = trial.coordinator.shoutVoice.advanceShout(
            held: false, delta: 8, events: [], isPlayerControlled: true
        )
        #expect(trial.coordinator.shoutMachine.isIdle)
        #expect(trial.coordinator.shoutState.voicedShout == nil)
        #expect(trial.world.spellCasts.isEmpty)
        #expect(trial.coordinator.shoutMachine.cooldown == 0)
    }

    /// A release the body cannot perform, or `InterruptCast`, ends the shout with no spell.
    @Test(arguments: [true, false]) func aBrokenOffShoutHasNoSpell(failsRelease: Bool) throws {
        var trial = try session()
        _ = trial.shout(holding: Self.frame, fire: false)
        let voice = trial.coordinator.shoutVoice
        if failsRelease {
            voice.voiceReleaseFailed(of: .player)
        }
        let commands = voice.advanceShout(
            held: false, delta: Self.frame,
            events: failsRelease ? [] : [ShoutGraphNames.interrupt], isPlayerControlled: true
        )
        #expect(commands == [.voiceAction(.interrupt, actor: .player)])
        #expect(trial.coordinator.shoutMachine.isIdle)
        #expect(trial.world.spellCasts.isEmpty)
    }
}

extension ShoutTests {
    @Test func aWordNeedsADragonSoul() throws {
        let trial = try session()
        let file = try ShoutPluginFixture.plugin()
        var data = MagicSessionData()
        data.shouts = ShoutStore(plugins: [(Self.plugin, file)])
        #expect(trial.coordinator.shoutReadout
            .unlockNextWord(of: trial.shout) == .refused(.wordAlreadyUnlocked))
        let fresh = MagicCoordinator(world: FakeMagicWorld(), data: data)
        let world = try #require(fresh.world as? FakeMagicWorld)
        world.changeShoutKnowledge(.teachWord(.plugin(
            name: Self.plugin.lowercased(), objectID: ShoutPluginFixture.Form.word1
        )))
        #expect(fresh.shoutReadout.unlockNextWord(of: trial.shout) == .refused(.noDragonSoul))
    }

    @Test func theMagicMenuListsALearnedShoutAndReadiesIt() throws {
        let trial = try session()
        let menu = trial.coordinator.magicMenu
        #expect(menu.magicMenuShouts.map(\.isReadied) == [true])
        #expect(menu.readyShout(at: 0, texts: .vanilla).hasPrefix("Put away"))
        #expect(menu.magicMenuShouts.map(\.isReadied) == [false])
        #expect(menu.readyShout(at: 0, texts: .vanilla).hasPrefix("Equipped"))
        #expect(menu.readyShout(at: 9, texts: .vanilla) == "No shout selected.")
        #expect(menu.shoutUnlockStep(at: 9, texts: .vanilla) == nil)
        #expect(menu.unlockShout(at: 9).text == "No shout selected.")
    }

    /// The card lists each word in dragon letters and translated, and the recharge of the
    /// last unlocked word.
    @Test func theShoutCardListsItsWordsAndRecharge() throws {
        let trial = try session()
        let card = try #require(trial.coordinator.magicMenu.magicMenuShouts.first?.card)
        guard case let .shout(words) = card.kind else {
            Issue.record("expected a shout card")
            return
        }
        #expect(words.map(\.dragon) == ["Y3", "Toor", ""])
        #expect(words.map(\.translation) == ["Yol", "Toor", ""])
        let unlocked = try trial.coordinator.shoutVoice.unlockedWordCount(
            of: #require(trial.coordinator.shouts[trial.shout])
        )
        #expect(words.map(\.isUnlocked) == (0 ..< 3).map { $0 < unlocked })
        #expect(card.effects == "Your voice is fire.")
        #expect(card.cost == (unlocked >= 2 ? 45 : 20))
    }

    @Test func aKnownWordWithoutASoulIsRefusedInTheMenu() throws {
        let file = try ShoutPluginFixture.plugin()
        var data = MagicSessionData()
        data.shouts = ShoutStore(plugins: [(Self.plugin, file)])
        let world = FakeMagicWorld()
        let coordinator = MagicCoordinator(world: world, data: data)
        world.changeShoutKnowledge(.teachWord(.plugin(
            name: Self.plugin.lowercased(), objectID: ShoutPluginFixture.Form.word1
        )))
        let menu = coordinator.magicMenu
        let texts = GameSettingTexts<ShoutMenuText>.vanilla
        #expect(menu.shoutUnlockStep(at: 0, texts: texts) == .refuse(texts[.failSpendSoul]))
        #expect(menu.unlockShout(at: 0).text.contains("noDragonSoul"))
    }

    /// docs/skyrim/progression/statistics.md, Shouts: the soul that fills the last word masters it.
    @Test func theLastUnlockedWordMastersTheShoutAndPlaysLearnAll() throws {
        let trial = try session()
        let world = FakeMagicWorld()
        let fresh = try MagicCoordinator(world: world, data: sessionData(souls: 5))
        world.changeShoutKnowledge(.addShout(trial.shout))
        for word in [ShoutPluginFixture.Form.word1, ShoutPluginFixture.Form.word2] {
            world.changeShoutKnowledge(.teachWord(.plugin(
                name: Self.plugin.lowercased(), objectID: word
            )))
        }
        let menu = fresh.magicMenu
        let first = menu.unlockShout(at: 0)
        let last = menu.unlockShout(at: 0)
        #expect(first.sound == ShoutUnlockReply.learnSingleSound)
        #expect(last.sound == ShoutUnlockReply.learnAllSound)
        #expect(fresh.effects?.store.miscStats.value("Shouts Mastered") == 1)
    }

    /// docs/skyrim/progression/statistics.md, Favourites: the Stats page names the most used.
    @Test func aShoutJoinsTheFavouritesAndTheStatsPageNamesIt() throws {
        var trial = try session()
        _ = trial.shout(holding: Self.frame)
        let store = try #require(trial.coordinator.effects?.store)
        #expect(store.miscStats.recentUses[.shout] == [trial.shout])

        let bolt = ReferenceKey.plugin(
            name: SpellbookFixture.pluginName.lowercased(),
            objectID: SpellbookFixture.Spell.firebolt
        )
        var stats = store.miscStats
        stats.noteUse(.spell, of: bolt)
        let texts = trial.coordinator.magicMenu.favoriteTexts(stats)
        #expect(texts["Favorite Shout"] == "Fire Breath")
        #expect(texts["Favorite Spell"] != nil)
        #expect(texts["Favorite School"] == "Destruction")
    }
}
