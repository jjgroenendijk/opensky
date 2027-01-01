// An NPC's shout as a voice cast, and the breath of a concentration shout, the player's too.
// See docs/skyrim/magic/shouts.md#an-npc-shout.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface

nonisolated extension VoiceGraphNews {
    /// Adds what the graph event `name` says to a voice cast.
    mutating func note(_ name: String) {
        if name.caseInsensitiveCompare(ShoutGraphNames.begin) == .orderedSame {
            began = true
        } else if name.caseInsensitiveCompare(ShoutGraphNames.spellFire) == .orderedSame {
            fired = true
        } else if name.caseInsensitiveCompare(ShoutGraphNames.interrupt) == .orderedSame {
            interrupted = true
        }
    }
}

extension MagicCoordinator.ShoutVoice {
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
        coordinator.shoutState.npcNews[key] = nil
        coordinator.shoutState.packageTargets[key] = nil
        coordinator.shoutState.voiceLines[key] = []
        coordinator.pendingCommands += [
            .equipShout(slot.shout, actor: key),
            .actorGraphFlag(NPCVoiceGraphNames.wantCastVoice, value: true, actor: key)
        ]
        return true
    }

    public func npcReleaseSeconds(of spell: ReferenceKey) -> Float {
        let settings = coordinator.rules.shouts
        return settings.combatRelease + ShoutCore.fullChargeHold(
            unlocked: wordSlot(of: spell)?.words ?? 1, settings: settings
        )
    }

    /// Starts the shout of a Shout package, which asks `packageShout(of:)` how it goes.
    public func startPackageShout(
        _ spell: ReferenceKey, at target: ReferenceKey, by holder: ActorValueHolder,
        justHeadtracks: Bool
    ) -> Bool {
        guard npcShout(spell, by: holder) else { return false }
        coordinator.shoutState.packageShouts[holder.key] = PackageShout(
            justHeadtracks: justHeadtracks, settings: coordinator.rules.shouts
        )
        coordinator.shoutState.packageTargets[holder.key] = target
        return true
    }

    public func packageShoutTarget(of actor: ReferenceKey) -> ReferenceKey? {
        let state = coordinator.shoutState
        guard state.npcVoices[actor] != nil || state.breaths[actor] != nil else { return nil }
        return state.packageTargets[actor]
    }

    /// How far the shout the actor's package started is. Nil when none runs: it never
    /// started, or its voice went quiet without the spell. A spoken shout is told once.
    public func packageShout(of actor: ReferenceKey) -> PackageShoutProgress? {
        coordinator.shoutState.packageShouts[actor]?.asked()
        let isCasting = coordinator.shoutState.npcVoices[actor] != nil
        let progress = coordinator.shoutState.packageShouts[actor]?.progress(isCasting: isCasting)
        if progress == .spoken {
            coordinator.shoutState.packageShouts[actor] = nil
        }
        return progress
    }

    /// `InterruptCast` on the voice caster: a breath stops, and a shout still in its words is
    /// lost. Its steps go on to their end, fire nothing, and start no recovery.
    @discardableResult
    public func interruptVoice(of actor: ReferenceKey) -> Bool {
        if endBreath(of: actor) {
            return true
        }
        guard actor == .player else {
            return coordinator.shoutState.npcVoices[actor]?.interrupt() ?? false
        }
        let wasShouting = coordinator.shoutState.voicedShout != nil
        coordinator.shoutMachine.cancel()
        coordinator.shoutState.voicedShout = nil
        return wasShouting
    }

    /// The body could not perform `ActionVoiceRelease`: the shout ends without its spell.
    public func voiceReleaseFailed(of actor: ReferenceKey) {
        if actor == .player {
            coordinator.shoutMachine.cancel()
            coordinator.shoutState.voicedShout = nil
        } else {
            endVoiceCast(of: actor)
        }
        coordinator.pendingCommands.append(.voiceAction(.interrupt, actor: actor))
    }

    /// The spell of the word the actor shouts now, until it leaves. The player's word is
    /// the one the hold has reached.
    func voicedSpell(of actor: ReferenceKey) -> ReferenceKey? {
        guard actor == .player else {
            let cast = coordinator.shoutState.npcVoices[actor]
            return cast.flatMap { $0.hasFired || $0.isInterrupted ? nil : $0.spell }
        }
        guard
            let shout = coordinator.shoutState.voicedShout.flatMap({ coordinator.shouts[$0] }),
            let words = voicedWords(of: shout), shout.words.indices.contains(words - 1)
        else { return nil }
        return shout.words[words - 1].spell?.key
    }

    public var breathingVoices: [BreathingVoice] {
        coordinator.shoutState.breaths.sorted { $0.key < $1.key }
            .map { BreathingVoice(caster: $0.key, spell: $0.value.spell) }
    }

    public func hearNPCGraphEvent(_ event: String, from actor: ReferenceKey) {
        coordinator.hearNPCSpellFire(event, from: actor)
        guard coordinator.shoutState.npcVoices[actor] != nil else { return }
        let began = coordinator.shoutState.npcNews[actor]?.began ?? false
        coordinator.shoutState.npcNews[actor, default: VoiceGraphNews()].note(event)
        if !began, coordinator.shoutState.npcNews[actor]?.began == true {
            coordinator.pendingCommands.append(.voiceAction(.start, actor: actor))
        }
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
        readout.recoveryLength = actor == .player ? coordinator.shoutMachine.cooldownTotal : nil
        readout.lines = lines.map(\.subtype.description)
        readout.breathSeconds = state.breaths[actor]?.seconds
        return readout
    }

    public func advanceNPCShouts(
        delta: Float, isShouting: (ReferenceKey) -> Bool?
    ) -> [MagicCommand] {
        let step = delta.isFinite ? max(delta, 0) : 0
        coordinator.shoutState.npcRecovery = coordinator.shoutState.npcRecovery
            .compactMapValues { $0 - step > 0 ? $0 - step : nil }
        for actor in coordinator.shoutState.npcVoices.keys.sorted() {
            let news = coordinator.shoutState.npcNews.removeValue(forKey: actor)
                ?? VoiceGraphNews()
            advanceVoiceCast(of: actor, by: step, news: news, isShouting: isShouting)
        }
        coordinator.shoutState.npcNews = [:]
        advancePackageShouts(by: step)
        coordinator.shoutState.ageFiredShout(
            by: step, isShouting: isShouting(.player), timeout: coordinator.rules.shouts.timeout
        )
        return coordinator.frameStep.takeCommands()
    }
}

extension MagicCoordinator.ShoutVoice {
    private func advanceVoiceCast(
        of actor: ReferenceKey, by step: Float, news: VoiceGraphNews,
        isShouting: (ReferenceKey) -> Bool?
    ) {
        breathe(for: actor, delta: step, isInterrupted: news.interrupted)
        guard var cast = coordinator.shoutState.npcVoices[actor] else { return }
        if news.interrupted, !cast.hasFired {
            endVoiceCast(of: actor)
            coordinator.pendingCommands.append(.voiceAction(.interrupt, actor: actor))
            return
        }
        let isBreathing = coordinator.shoutState.breaths[actor] != nil
        let steps = cast.advance(
            delta: step, news: news,
            isVoiceBusy: isBreathing || (cast.hasFired && isShouting(actor) == true),
            settings: coordinator.rules.shouts
        )
        coordinator.shoutState.npcVoices[actor] = cast
        for voiceStep in steps {
            switch voiceStep {
            case let .line(line):
                coordinator.shoutState.voiceLines[actor, default: []].append(line)
                coordinator.pendingCommands.append(.voicePowerLine(line.subtype, actor: actor))
            case .release:
                coordinator.pendingCommands.append(.voiceAction(.release, actor: actor))
            case .fire:
                coordinator.shoutState.npcRecovery[actor] = fireNPCShout(cast, by: actor)
                coordinator.shoutState.packageShouts[actor]?.hasFired = true
                stopWantingVoice(actor)
            case .end:
                // A cancel keeps the recovery of a fired spell; before firing there is none.
                endVoiceCast(of: actor)
            }
        }
    }

    /// Frees the voice without an action.
    private func endVoiceCast(of actor: ReferenceKey) {
        coordinator.shoutState.breaths[actor] = nil
        guard
            let cast = coordinator.shoutState.npcVoices.removeValue(forKey: actor), !cast.hasFired
        else { return }
        stopWantingVoice(actor)
    }

    private func stopWantingVoice(_ actor: ReferenceKey) {
        coordinator.pendingCommands.append(
            .actorGraphFlag(NPCVoiceGraphNames.wantCastVoice, value: false, actor: actor)
        )
    }

    private func advancePackageShouts(by step: Float) {
        for actor in coordinator.shoutState.packageShouts.keys.sorted() {
            let isCasting = coordinator.shoutState.npcVoices[actor] != nil
            let goesOn = coordinator.shoutState.packageShouts[actor]?
                .advance(step, isCasting: isCasting) ?? false
            if !goesOn {
                coordinator.shoutState.packageShouts[actor] = nil
            }
        }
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
        startBreath(of: resolved, by: actor)
        let multiplier = ActorValueIdentity.index(named: "Shout Recovery Mult")
            .flatMap { coordinator.effects?.values.value(at: $0, on: holder) } ?? 1
        let recovery = ShoutCore.cooldown(
            recovery: slot.word.entry.recoveryTime,
            multiplier: multiplier
        )
        return recovery > 0 ? recovery : nil
    }

    /// A shout word, the shout it is from, and its slot counted from 1.
    struct WordSlot {
        let shout: ReferenceKey
        let word: ResolvedShoutWord
        let words: Int
    }

    /// The highest word slot whose spell is `spell`: the words of one shout can share a spell.
    private func wordSlot(of spell: ReferenceKey) -> WordSlot? {
        var best: WordSlot?
        for (key, shout) in coordinator.shouts.sorted(by: { $0.key < $1.key }) {
            guard
                let index = shout.words.lastIndex(where: { $0.spell?.key == spell }),
                index + 1 > best?.words ?? 0
            else { continue }
            best = WordSlot(shout: key, word: shout.words[index], words: index + 1)
        }
        return best
    }
}

extension MagicCoordinator.ShoutVoice {
    /// A concentration spell goes on after it fired.
    func startBreath(of spell: ResolvedSpell, by actor: ReferenceKey) {
        guard spell.data?.castingType == .concentration else { return }
        coordinator.shoutState.breaths[actor] = VoiceBreath(spell: spell)
    }

    /// One frame of a breath: it applies again when due, until its cast time is over.
    func breathe(for actor: ReferenceKey, delta: Float, isInterrupted: Bool) {
        guard var breath = coordinator.shoutState.breaths[actor] else { return }
        let applies = breath.advance(delta)
        coordinator.shoutState.breaths[actor] = breath
        guard !isInterrupted, !breath.isOver else {
            endBreath(of: actor)
            return
        }
        if applies, let holder = coordinator.world.actorValueHolder(for: actor) {
            _ = coordinator.caster?.apply(breath.spell, caster: holder)
        }
    }

    /// - Returns: false when the actor does not breathe.
    @discardableResult
    private func endBreath(of actor: ReferenceKey) -> Bool {
        guard coordinator.shoutState.breaths.removeValue(forKey: actor) != nil else { return false }
        coordinator.pendingCommands.append(.voiceAction(.interrupt, actor: actor))
        return true
    }
}
