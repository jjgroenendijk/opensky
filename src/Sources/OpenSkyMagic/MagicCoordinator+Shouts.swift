// The player's shout: the key feeds `ShoutMachine`, the graph hears `bWantCastVoice`
// and `shoutRelease`, and the spell of the shouted word fires on the exhale's
// `Voice_SpellFire_Event`. Entry point 82 (Mod Shout OK) gates it. See docs/skyrim/magic/shouts.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyWorldState

/// The graph names a shout uses (`0_master.hkx`, `shout_behavior.hkx`).
nonisolated public enum ShoutGraphNames: Sendable {
    /// Raised at the release; the graph plays the exhale.
    public static let release = "shoutRelease"
    /// The exhale clips' annotation at the frame the voice leaves the mouth. Two
    /// vanilla clips spell it `Voice_Spellfire_Event`, so the match ignores case.
    public static let spellFire = "Voice_SpellFire_Event"

    /// Every event the shout runtime acts on when the graph fires it.
    public static let observedEvents = [spellFire]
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

    /// An NPC starts a voice cast of `spell`, a word's spell. False while its voice
    /// recovers or casts, or when no shout has the spell. See docs/skyrim/magic/shouts.md.
    @discardableResult
    public func npcShout(_ spell: ReferenceKey, by holder: ActorValueHolder) -> Bool {
        let key = holder.key
        guard
            coordinator.caster != nil,
            coordinator.shoutState.npcVoices[key] == nil,
            (coordinator.shoutState.npcRecovery[key] ?? 0) <= 0,
            let slot = wordSlot(of: spell)
        else { return false }
        coordinator.shoutState.npcVoices[key] = NPCVoiceCast(spell: spell, words: slot.words)
        coordinator.shoutState.npcFireHeard.remove(key)
        coordinator.shoutState.voiceLines[key] = []
        coordinator.pendingCommands.append(
            .actorGraphFlag(NPCVoiceGraphNames.wantCastVoice, value: true, actor: key)
        )
        return true
    }

    /// `InterruptCast` on the voice caster: a shout still in its words is lost. Its steps go
    /// on to their end, fire nothing, and start no recovery.
    @discardableResult
    public func interruptVoice(of actor: ReferenceKey) -> Bool {
        guard actor == .player else {
            return coordinator.shoutState.npcVoices[actor]?.interrupt() ?? false
        }
        defer { coordinator.shoutState.voicedShout = nil }
        return coordinator.shoutState.voicedShout != nil
    }

    /// The spell of the word the actor shouts now, until it leaves. The player's word is
    /// the one the hold has reached.
    func voicedSpell(of actor: ReferenceKey) -> ReferenceKey? {
        guard actor == .player else {
            let cast = coordinator.shoutState.npcVoices[actor]
            return cast.flatMap { $0.hasFired || $0.isInterrupted ? nil : $0.spell }
        }
        guard let shout = coordinator.shoutState.voicedShout.flatMap({ coordinator.shouts[$0] })
        else { return nil }
        let words: Int
        switch coordinator.shoutMachine.phase {
        case .idle: return nil
        case let .exhaling(count, _): words = count
        case let .inhaling(held):
            words = ShoutCore.words(
                held: held, unlocked: unlockedWordCount(of: shout),
                settings: coordinator.rules.shouts
            )
        }
        return shout.words.indices.contains(words - 1) ? shout.words[words - 1].spell?.key : nil
    }

    public func hearNPCGraphEvent(_ event: String, from actor: ReferenceKey) {
        coordinator.hearNPCSpellFire(event, from: actor)
        guard
            coordinator.shoutState.npcVoices[actor] != nil,
            event.caseInsensitiveCompare(ShoutGraphNames.spellFire) == .orderedSame
        else { return }
        coordinator.shoutState.npcFireHeard.insert(actor)
    }

    /// The actor's voice cast and recovery; for the player, the lines of its last shout.
    public func npcVoiceCast(of actor: ReferenceKey) -> NPCVoiceCastReadout? {
        let state = coordinator.shoutState
        let recovery = actor == .player
            ? max(coordinator.shoutMachine.cooldown, 0) : state.npcRecovery[actor] ?? 0
        let cast = state.npcVoices[actor]
        let lines = state.voiceLines[actor] ?? []
        guard cast != nil || recovery > 0 || !lines.isEmpty else { return nil }
        var readout = NPCVoiceCastReadout(
            spell: cast.flatMap { $0.hasFired || $0.isInterrupted ? nil : $0.spell },
            words: cast?.words ?? 0,
            seconds: cast?.clock ?? state.playerVoiceClock ?? 0, recoverySeconds: recovery
        )
        readout.lines = lines.map(\.subtype.description)
        return readout
    }

    public func advanceNPCShouts(
        delta: Float, isShouting: (ReferenceKey) -> Bool?
    ) -> [MagicCommand] {
        let step = delta.isFinite ? max(delta, 0) : 0
        var state = coordinator.shoutState
        state.npcRecovery = state.npcRecovery.compactMapValues { $0 - step > 0 ? $0 - step : nil }
        for (actor, var cast) in state.npcVoices.sorted(by: { $0.key < $1.key }) {
            let steps = cast.advance(
                delta: step, heardFire: state.npcFireHeard.contains(actor),
                isShouting: cast.hasFired ? isShouting(actor) : nil,
                settings: coordinator.rules.shouts
            )
            state.npcVoices[actor] = cast
            for voiceStep in steps {
                switch voiceStep {
                case let .line(line):
                    state.voiceLines[actor, default: []].append(line)
                    coordinator.pendingCommands.append(.voicePowerLine(line.subtype, actor: actor))
                case .fire:
                    state.npcRecovery[actor] = fireNPCShout(cast, by: actor)
                    coordinator.pendingCommands.append(.actorGraphFlag(
                        NPCVoiceGraphNames.wantCastVoice, value: false, actor: actor
                    ))
                case .end:
                    // A cancel keeps the recovery of a fired spell; before firing there is none.
                    state.npcVoices[actor] = nil
                    if !cast.hasFired {
                        coordinator.pendingCommands.append(.actorGraphFlag(
                            NPCVoiceGraphNames.wantCastVoice, value: false, actor: actor
                        ))
                    }
                }
            }
        }
        state.npcFireHeard = []
        coordinator.shoutState = state
        return coordinator.frameStep.takeCommands()
    }

    /// Fires the word's spell and returns the voice's recovery: the word's recovery time
    /// times the actor's `Shout Recovery Mult`.
    private func fireNPCShout(_ cast: NPCVoiceCast, by actor: ReferenceKey) -> Float? {
        guard
            let caster = coordinator.caster,
            let holder = coordinator.world.actorValueHolder(for: actor),
            let slot = wordSlot(of: cast.spell),
            let resolved = slot.word.spell
        else { return nil }
        coordinator.casterBridge.spellWasCast(cast.spell, by: actor)
        _ = caster.apply(resolved, caster: holder)
        let multiplier = ActorValueIdentity.index(named: "Shout Recovery Mult")
            .flatMap { coordinator.effects?.values.value(at: $0, on: holder) } ?? 1
        let recovery = ShoutCore.cooldown(
            recovery: slot.word.entry.recoveryTime,
            multiplier: multiplier
        )
        return recovery > 0 ? recovery : nil
    }

    /// The shout word whose spell is `spell`, and its slot counted from 1.
    private func wordSlot(of spell: ReferenceKey) -> (word: ResolvedShoutWord, words: Int)? {
        for shout in coordinator.shouts.values {
            if let index = shout.words.firstIndex(where: { $0.spell?.key == spell }) {
                return (shout.words[index], index + 1)
            }
        }
        return nil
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
        let fired = events
            .contains { $0.caseInsensitiveCompare(ShoutGraphNames.spellFire) == .orderedSame }
        let unlocked = coordinator.shoutState.voicedShout.flatMap { coordinator.shouts[$0] }
            .map(unlockedWordCount) ?? 0
        switch coordinator.shoutMachine.advance(
            input: (held, fired), delta: delta, unlockedWords: unlocked,
            settings: coordinator.rules.shouts
        ) {
        case .none: break
        case .release: coordinator.pendingCommands
            .append(.playerGraphEvent(ShoutGraphNames.release))
        case let .fire(words): fireShout(words: words)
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
        let multiplier = ActorValueIdentity.index(named: "Shout Recovery Mult")
            .flatMap { coordinator.effects?.values.value(at: $0, on: .player) } ?? 1
        let cooldown = ShoutCore.cooldown(
            recovery: shout.words[words - 1].entry.recoveryTime, multiplier: multiplier
        )
        coordinator.shoutMachine.startCooldown(cooldown)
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
                frozenLevel: coordinator.caster?.spellbook.store.frozenLeveledLevel(of: holder.key)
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
