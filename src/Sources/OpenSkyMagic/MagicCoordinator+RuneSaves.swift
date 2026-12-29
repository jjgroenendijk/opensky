// Keeps the waiting runes in the world state, and brings them back after a load
// (docs/skyrim/magic/runes.md#in-a-save).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyWorldState

extension MagicCoordinator.RunePlacement {
    var runeSaves: RuneSaves {
        RuneSaves(placement: self)
    }

    struct RuneSaves {
        let placement: MagicCoordinator.RunePlacement
    }
}

extension MagicCoordinator.RunePlacement.RuneSaves {
    private var coordinator: MagicCoordinator {
        placement.coordinator
    }

    /// A load changes the state behind the coordinator, which then takes its runes from it.
    func restoreIfChanged() {
        guard let spellbook = coordinator.caster?.spellbook else { return }
        let state = spellbook.store.component(PlacedRunesState.self, for: .player)
            ?? PlacedRunesState()
        guard state != coordinator.runeState.saved else { return }
        coordinator.runeState.saved = state
        coordinator.runeState.runes = RuneCore.limited(
            state.runes.compactMap { rune(from: $0, spells: spellbook.spells) },
            settings: coordinator.rules.runes, playerLimit: placement.playerRuneLimit()
        )
    }

    func keep() {
        let state = PlacedRunesState(runes: coordinator.runeState.runes.map(saved))
        guard state != coordinator.runeState.saved, let store = coordinator.caster?.spellbook.store
        else { return }
        coordinator.runeState.saved = state
        store.set(state, for: .player)
    }

    /// Nil when the load order no longer has the spell.
    private func rune(from saved: SavedRune, spells: SpellStore) -> PlacedRune? {
        guard let spell = spells.spell(key: saved.spell) else { return nil }
        var payload = spell.payload(caster: saved.caster)
        let entries = payload.entries
        guard entries.count == saved.strengths.count else { return nil }
        payload = payload.with(zip(entries, saved.strengths).map { entry, strength in
            MagicItemEffect(
                effect: entry.effect, magnitude: strength.magnitude, area: strength.area,
                duration: strength.duration, conditions: entry.conditions
            )
        })
        payload.isDualCast = saved.flags.contains(.dualCast)
        payload.hasNoCaster = saved.flags.contains(.hasNoCaster)
        payload.earnsSkillOnLanding = saved.flags.contains(.earnsSkillOnLanding)
        payload.hand = saved.hand
        var rune = placement.numbered(PlacedRune(
            payload: payload, position: saved.position, body: placement.body(of: payload)
        ))
        rune.cell = saved.cell
        rune.age = saved.age
        rune.fuse = MineFuse(
            remaining: saved.countdown?.remaining, trigger: saved.countdown?.trigger,
            ignoresPlayer: saved.flags.contains(.ignoresPlayer)
        )
        return rune
    }

    private func saved(_ rune: PlacedRune) -> SavedRune {
        let payload = rune.payload
        var saved = SavedRune(spell: payload.spell, caster: payload.caster)
        saved.hand = payload.hand
        saved.strengths = payload.entries.map {
            SavedRune.Strength(magnitude: $0.magnitude, area: $0.area, duration: $0.duration)
        }
        let flags: [(SavedRune.Flags, Bool)] = [
            (.dualCast, payload.isDualCast), (.hasNoCaster, payload.hasNoCaster),
            (.earnsSkillOnLanding, payload.earnsSkillOnLanding),
            (.ignoresPlayer, rune.fuse.ignoresPlayer)
        ]
        saved.flags = flags.reduce(into: []) { result, flag in
            if flag.1 { result.insert(flag.0) }
        }
        saved.position = rune.position
        saved.cell = rune.cell
        saved.age = rune.age
        if let trigger = rune.fuse.trigger, let remaining = rune.fuse.remaining {
            saved.countdown = SavedRune.Countdown(trigger: trigger, remaining: remaining)
        }
        return saved
    }
}
