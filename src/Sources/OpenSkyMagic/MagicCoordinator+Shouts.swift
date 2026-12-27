// The player's shout: the key feeds `ShoutMachine`, the graph hears `bWantCastVoice` and the
// voice actions, and the spell of the shouted word fires on the exhale's
// `Voice_SpellFire_Event`. Entry point 82 (Mod Shout OK) gates it. See docs/skyrim/magic/shouts.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyWorldState

/// The graph names a shout uses (`0_master.hkx`, `shout_behavior.hkx`).
nonisolated public enum ShoutGraphNames: Sendable {
    /// The graph's answer to `bWantCastVoice`: the voice may start.
    public static let begin = "BeginCastVoice"
    /// Breaks the voice cast off.
    public static let interrupt = "InterruptCast"
    /// The exhale clips' annotation at the frame the voice leaves the mouth. Two
    /// vanilla clips spell it `Voice_Spellfire_Event`, so the match ignores case.
    public static let spellFire = "Voice_SpellFire_Event"

    /// Every event the shout runtime acts on when the graph fires it.
    public static let observedEvents = [begin, spellFire, interrupt]
}

nonisolated enum ShoutRefusal: Equatable, Sendable {
    /// Entry point 82 left the value at or below 0; `AllowShoutingPerk` adds 1.
    case notAllowed
    case recovering(seconds: Float)
    case noShoutEquipped
    case noWordUnlocked
    /// UESP: a hand that casts cannot shout (`sMagicCastShoutWhileCasting`).
    case casting
    case unknownShout
    case wordNotKnown
    case wordAlreadyUnlocked
    case noDragonSoul
    /// The rider of a flying mount may not use this shout.
    case notFromFlyingMount
}

nonisolated enum ShoutOutcome: Equatable, Sendable {
    case idle
    case shouted(shout: String, words: Int, cooldown: Float)
    case refused(ShoutRefusal)
    /// `mastered` when the unlock left every word of the shout unlocked.
    case unlocked(word: String, soulsLeft: Int, mastered: Bool)
    case learned(shout: String)
    case equipped(shout: String)
}

extension MagicCoordinator.ShoutVoice {
    static func shoutsByKey(_ store: ShoutStore?) -> [ReferenceKey: ResolvedShout] {
        var byKey: [ReferenceKey: ResolvedShout] = [:]
        for (id, shout) in store?.shouts ?? [:] {
            byKey[ReferenceKey(resolved: id)] = shout
        }
        return byKey
    }

    /// The shouts on an NPC's own and race spell lists (`SPLO` entries that name a `SHOU`).
    public func npcShouts(of holder: ActorValueHolder) -> [ResolvedShout] {
        ShoutChecks(voice: self).npcShouts(of: holder)
    }

    var equippedShout: ResolvedShout? {
        coordinator.world.shoutKnowledge.equipped.flatMap { coordinator.shouts[$0] }
    }

    func unlockedWordCount(of shout: ResolvedShout) -> Int {
        ShoutCore.unlockedWordCount(
            wordKeys(of: shout),
            unlocked: coordinator.world.shoutKnowledge.unlockedWords
        )
    }

    func wordKeys(of shout: ResolvedShout) -> [ReferenceKey?] {
        shout.words.map { $0.word.map { ReferenceKey(resolved: $0.id) } }
    }

    /// One frame of the shout key. `events` are the player graph's events since the last frame.
    public func advanceShout(
        held: Bool, delta: Float, events: [String], isPlayerControlled: Bool
    ) -> [MagicCommand] {
        let keyHeld = held && isPlayerControlled
        if keyHeld, !coordinator.shoutState.wasShoutHeld, coordinator.shoutMachine.isIdle {
            if let power = coordinator.world.shoutKnowledge.equippedPower {
                castPower(power)
            } else {
                beginShout()
            }
        }
        coordinator.shoutState.wasShoutHeld = keyHeld
        let panelHeld = (coordinator.shoutState.panelShoutHold ?? 0) > 0
        coordinator.shoutState.panelShoutHold = coordinator.shoutState.panelShoutHold
            .map { $0 - delta }
            .flatMap { $0 > 0 ? $0 : nil }
        let held = keyHeld || panelHeld
        var news = VoiceGraphNews()
        for event in events {
            news.note(event)
        }
        if news.began, !coordinator.shoutMachine.isIdle {
            coordinator.pendingCommands.append(.voiceAction(.start, actor: .player))
        }
        breathe(for: .player, delta: delta, isInterrupted: news.interrupted)
        if news.interrupted, coordinator.shoutState.voicedShout != nil {
            coordinator.shoutMachine.cancel()
            coordinator.shoutState.voicedShout = nil
            coordinator.pendingCommands.append(.voiceAction(.interrupt, actor: .player))
        }
        let unlocked = coordinator.shoutState.voicedShout.flatMap { coordinator.shouts[$0] }
            .map(unlockedWordCount) ?? 0
        switch coordinator.shoutMachine.advance(
            input: (held, news), delta: delta, unlockedWords: unlocked,
            settings: coordinator.rules.shouts
        ) {
        case .none: break
        case .release: coordinator.pendingCommands
            .append(.voiceAction(.release, actor: .player))
        case let .fire(words): fireShout(words: words)
        case .cancel: coordinator.shoutState.voicedShout = nil
        }
        advancePlayerVoiceLines(delta: delta, unlocked: unlocked)
        return coordinator.frameStep.takeCommands()
    }

    /// The player speaks the same voice power lines as an NPC, at the same times from the
    /// press. The word count is the one the hold has reached by then.
    private func advancePlayerVoiceLines(delta: Float, unlocked: Int) {
        let settings = coordinator.rules.shouts
        guard
            let before = coordinator.shoutState.playerVoiceClock,
            before < settings.thirdWordHold
        else { return }
        let now = before + (delta.isFinite ? max(delta, 0) : 0)
        coordinator.shoutState.playerVoiceClock = now
        let words: Int = switch coordinator.shoutMachine.phase {
        case let .inhaling(held): ShoutCore.words(
                held: held,
                unlocked: unlocked,
                settings: settings
            )
        case let .exhaling(words, _): words
        case .idle: lastShoutWords
        }
        var lines: [VoicePowerLine] = []
        if before < settings.secondWordHold, now >= settings.secondWordHold {
            lines.append(.start(words: words))
        }
        if
            before < settings.thirdWordHold, now >= settings.thirdWordHold,
            let end = VoicePowerLine.end(words: words)
        {
            lines.append(end)
        }
        for line in lines {
            coordinator.shoutState.voiceLines[.player, default: []].append(line)
            coordinator.pendingCommands.append(.voicePowerLine(line.subtype, actor: .player))
        }
    }

    private var lastShoutWords: Int {
        if case let .shouted(_, words, _) = coordinator.shoutState.lastShout {
            return words
        }
        return 1
    }

    /// The press: every refusal is checked here, so a held key that was refused stays quiet.
    @discardableResult
    func beginShout() -> ShoutOutcome {
        if let refusal = shoutRefusal() {
            if refusal == .casting {
                coordinator.pendingCommands
                    .append(.notice(coordinator.texts.castNotices[.shoutWhileCasting]))
            } else if refusal == .notFromFlyingMount {
                coordinator.pendingCommands
                    .append(.notice(coordinator.texts.castNotices[.flyingMountNoCast]))
            }
            return noteShout(.refused(refusal))
        }
        coordinator.shoutState.voicedShout = coordinator.world.shoutKnowledge.equipped
        coordinator.shoutMachine.begin()
        coordinator.shoutState.playerVoiceClock = 0
        coordinator.shoutState.playerShoutAge = 0
        coordinator.shoutState.firedWords = nil
        coordinator.shoutState.voiceLines[.player] = []
        return coordinator.shoutState.lastShout
    }

    func shoutRefusal() -> ShoutRefusal? {
        ShoutChecks(voice: self).refusal()
    }

    private func fireShout(words: Int) {
        defer { coordinator.shoutState.voicedShout = nil }
        guard
            let key = coordinator.shoutState.voicedShout, let shout = coordinator.shouts[key],
            shout.words.indices.contains(words - 1),
            let spell = shout.words[words - 1].spell,
            let caster = coordinator.caster,
            let holder = coordinator.world.actorValueHolder(for: .player)
        else { return }
        // First, because a cast ends Etherealize and Become Ethereal starts it.
        coordinator.casterBridge.spellWasCast(spell.key, by: .player)
        _ = caster.apply(spell, caster: holder)
        startBreath(of: spell, by: .player)
        let multiplier = ActorValueIdentity.index(named: "Shout Recovery Mult")
            .flatMap { coordinator.effects?.values.value(at: $0, on: .player) } ?? 1
        let cooldown = ShoutCore.cooldown(
            recovery: shout.words[words - 1].entry.recoveryTime, multiplier: multiplier
        )
        coordinator.shoutMachine.startCooldown(cooldown)
        coordinator.shoutState.firedWords = words
        coordinator.pendingCommands.append(.playerShouted(words: words))
        coordinator.incrementStat("Times Shouted")
        coordinator.noteFavoriteUse(.shout, of: key)
        noteShout(.shouted(shout: shout.displayName, words: words, cooldown: cooldown))
    }

    @discardableResult
    func noteShout(_ outcome: ShoutOutcome) -> ShoutOutcome {
        coordinator.shoutState.lastShout = outcome
        return outcome
    }
}

extension MagicCoordinator.ShoutVoice {
    /// The player's shout cooldown a save brought back, in seconds.
    public func restoreShoutCooldown(_ seconds: Float) {
        coordinator.shoutMachine.startCooldown(seconds)
    }
}

extension MagicCoordinator.ShoutVoice {
    /// The NPC's shout list and the checks the player's shout passes first.
    struct ShoutChecks {
        let voice: MagicCoordinator.ShoutVoice

        func npcShouts(of holder: ActorValueHolder) -> [ResolvedShout] {
            let coordinator = voice.coordinator
            guard
                let shoutStore = coordinator.shoutStore,
                let spellBaselines = coordinator.spellBaselines,
                let spellPluginName = coordinator.spellPluginName else { return [] }
            let roll = spellBaselines.templates.leveling.roll(
                of: holder,
                frozen: coordinator.caster?.spellbook.store.frozenLeveledRoll(of: holder.key)
            )
            return spellBaselines.baseline(for: holder.subject, roll: roll).all.compactMap {
                shoutStore.resolve($0, fromPlugin: spellPluginName)
            }
        }

        /// Entry point 82 on a base of 0: `AllowShoutingPerk` adds 1 once its quest stage is
        /// done.
        var isShoutAllowed: Bool {
            voice.coordinator.world.perkModified(
                0, at: .modShoutOK, on: .player,
                subjects: PerkEvaluationSubjects(owner: .player), seams: ConditionContext()
            ) > 0
        }

        func refusal() -> ShoutRefusal? {
            let coordinator = voice.coordinator
            guard isShoutAllowed else { return .notAllowed }
            guard coordinator.shoutMachine.cooldown <= 0
            else { return .recovering(seconds: coordinator.shoutMachine.cooldown) }
            guard let shout = voice.equippedShout else { return .noShoutEquipped }
            guard voice.unlockedWordCount(of: shout) > 0 else { return .noWordUnlocked }
            if
                coordinator.world.isOnFlyingMount(.player),
                !FlyingMountSpellRules.allows(shout, lists: coordinator.rules.flyingMountSpells)
            {
                return .notFromFlyingMount
            }
            let casting = SpellHand.allCases
                .contains { coordinator.caster?.phase(of: $0).isCasting ?? false }
            return casting ? .casting : nil
        }
    }
}
