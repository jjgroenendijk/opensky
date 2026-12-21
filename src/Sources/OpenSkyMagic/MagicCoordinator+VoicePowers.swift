// Powers in the voice slot: readying one takes the shout's place, and the shout button
// casts it. See docs/skyrim/magic/spellcasting.md#abilities-and-powers.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

extension MagicCoordinator.ShoutVoice {
    /// A shout in progress keeps the voice.
    func equipPower(_ power: ResolvedSpell) -> CastingActionOutcome {
        guard coordinator.shoutState.voicedShout == nil else {
            return .readyFailed(spell: power.displayName, reason: "a shout is in progress")
        }
        coordinator.world.changeShoutKnowledge(.equipPower(power.key))
        return .readied(
            SpellEquipChange(hands: [], unequippedSpells: [], unequippedItems: []),
            spell: power.displayName, unequipped: []
        )
    }

    /// The press of the shout button with a power in the slot.
    func castPower(_ power: ReferenceKey) {
        guard
            let caster = coordinator.caster,
            let holder = coordinator.world.actorValueHolder(for: .player)
        else { return }
        let outcome = caster.castPower(power, on: holder)
        coordinator.recordCasting(.cast(outcome))
        guard let failure = outcome.failure, let notice = CastNoticeText.notice(for: failure)
        else { return }
        coordinator.pendingCommands.append(.notice(coordinator.texts.castNotices[notice]))
    }
}

extension CasterRuntime {
    /// Casts a power from the voice slot. It takes no hand and applies at once
    /// (docs/opensky/unverified-values.md).
    func castPower(_ key: ReferenceKey, on caster: ActorValueHolder) -> SpellCastOutcome {
        guard spellbook.state(of: caster).knows(key), let power = castable(key) else {
            return .failed(.unknownSpell(key))
        }
        if let refusal = refusal(for: power, key: key, caster: caster) {
            tally.note(refusal)
            return .failed(refusal)
        }
        let cost = cost(of: power, caster: caster)
        pay(cost, for: power, caster: caster)
        world?.spellWasCast(key, by: caster.key)
        let stored = apply(power, caster: caster)
        notePowerSpent(power, caster: caster)
        tally.noteCast()
        return .cast(SpellCastResult(
            magickaSpent: cost, entryCount: power.record.effects.count,
            storedCount: stored, isDualCast: false
        ))
    }
}
