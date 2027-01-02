import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkySessionInterface

/// The magic of the NPC fighters, over the session's caster, voice, and item use.
struct CombatMagicAdapter {
    let game: any CombatSpellCastsHost

    /// The dragons' graph limits how far the head turns, in degrees.
    static let headingMaximum = "LookAtHeadingMaxAngle"

    private func holder(_ key: ReferenceKey) -> ActorValueHolder? {
        game.actorWorld.actorValueHolder(for: key)
    }
}

extension CombatMagicAdapter: CombatMagicPort {
    func magicSources(of key: ReferenceKey, heldOnly: Bool) -> [NPCMagicSource] {
        holder(key).map { game.magic.npcSources.sources(of: $0, heldOnly: heldOnly) } ?? []
    }

    func readiedSpell(in hand: SpellHand, of key: ReferenceKey) -> ReferenceKey? {
        guard let caster = game.magic.caster, let holder = holder(key) else { return nil }
        return caster.spellbook.state(of: holder).spell(in: hand)
    }

    func caster(of key: ReferenceKey) -> CombatCaster? {
        guard
            let runtime = game.magic.caster, let values = game.actorValues.runtime,
            let holder = holder(key)
        else { return nil }
        var caster = CombatCaster()
        caster.magicka = values.current(of: holder).magicka
        caster.magickaMaximum = values.maximums(of: holder).magicka
        caster.magickaRegeneration = game.actorValues.gainPerSecond(.magicka, of: holder)
        let book = runtime.spellbook.state(of: holder)
        for hand in SpellHand.allCases {
            caster.phases[hand] = runtime.phase(of: hand, on: key)
            caster.readied[hand] = book.spell(in: hand)
        }
        caster.staffCharge = game.magic.npcSources.staffCharges(of: holder)
        caster.isReanimated = game.magic.reanimatedActors.contains(key)
        caster.voice = voice(of: key)
        return caster
    }

    /// A graph without the ready variable reads false, and so does a body with no graph.
    private func voice(of key: ReferenceKey) -> CombatVoice {
        var voice = CombatVoice()
        voice.isReady = game.actorGraphWorld.graphInstance(of: key)?
            .variable(named: NPCVoiceGraphNames.voiceReady)
            .map { $0.realValue != 0 } ?? false
        if let cast = game.magic.shoutVoice.npcVoiceCast(of: key) {
            voice.recovery = cast.recoverySeconds
            voice.holdsSpell = cast.spell != nil
            voice.isCasting = cast.spell != nil || cast.breathSeconds != nil
        }
        return voice
    }

    func isRunning(_ spell: ReferenceKey, on key: ReferenceKey) -> Bool {
        holder(key).map { game.magic.npcSources.isRunning(spell, on: $0) } ?? false
    }

    func allows(
        _ effect: ResolvedSpellEffect, on key: ReferenceKey, by caster: ReferenceKey
    ) -> Bool {
        holder(key).map { game.magic.npcSources.holds(effect, on: $0, by: caster) } ?? false
    }

    func holds(
        _ conditions: ConditionList, subject: ReferenceKey?, target: ReferenceKey?
    ) -> Bool {
        game.magic.npcSources.holds(conditions, subject: subject, target: target)
    }

    func share(of index: Int32, of key: ReferenceKey) -> Float? {
        holder(key).flatMap { game.actorValues.runtime?.fraction(at: index, on: $0) }
    }

    func boundWeapon(of effect: ResolvedSpellEffect) -> FormID? {
        game.magic.npcSources.boundWeapon(of: effect)
    }

    func isDark(for key: ReferenceKey) -> Bool {
        game.aiWorld.combatIsDark(for: key)
    }

    func isInPlainBleedout(_ key: ReferenceKey) -> Bool {
        game.ragdoll.isBleedingOut(key) && !game.ragdoll.isDownedEssential(key)
    }

    func shoutAim(of key: ReferenceKey, with spell: ReferenceKey) -> CombatShoutAim {
        var aim = CombatShoutAim()
        aim.releaseSeconds = game.magic.shoutVoice.npcReleaseSeconds(of: spell)
        guard let flags = game.effectsWorld.race(of: key)?.flags else { return aim }
        aim.alignsWithNode = flags.contains(.aimsFromMagicNode)
        aim.tracksHead = flags.contains(.usesGraphHeadTracking)
        if
            let degrees = game.actorGraphWorld.graphInstance(of: key)?
                .variable(named: Self.headingMaximum)?.realValue
        {
            aim.setHeadingMaximum(degrees: degrees)
        }
        return aim
    }

    // MARK: - Calls

    func begin(in hand: SpellHand, dual: Bool, by key: ReferenceKey) -> Bool {
        guard let runtime = game.magic.caster, let holder = holder(key) else { return false }
        let outcome = dual ? runtime.beginDual(on: holder) : runtime.begin(hand, on: holder)
        return outcome.failure == nil
    }

    func release(in hand: SpellHand, by key: ReferenceKey) -> Bool {
        game.magic.releaseNPCSpell(hand, by: key)
    }

    func stop(in hand: SpellHand, by key: ReferenceKey, losesPayment: Bool) {
        guard let runtime = game.magic.caster, let holder = holder(key) else { return }
        runtime.cancel(hand, on: holder, losesPayment: losesPayment)
    }

    func shout(_ spell: ReferenceKey, by key: ReferenceKey) -> Bool {
        holder(key).map { game.magic.shoutVoice.npcShout(spell, by: $0) } ?? false
    }

    func drink(_ item: FormID, by key: ReferenceKey) -> Bool {
        game.magic.itemUse.feed(key, item)
    }
}
