// What a started effect shows outside a hit: the looks on a spell's own caster, those of an
// effect that wakes or was loaded, and the modifier of a cast.
// See docs/skyrim/magic/held-spells.md#what-each-hit-sends.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

extension MagicCoordinator.CasterBridge {
    /// The sound, shader, and art of the effects a spell just started on its own caster.
    func showOnCaster(
        _ entries: [MagicItemEffect], origin: (plugin: String, source: ActiveEffectSource),
        isDualCast: Bool, caster: ReferenceKey
    ) {
        guard origin.source.kind == .spell, let runtime = coordinator.effects else { return }
        var payload = SpellPayload(
            shown: origin.source.record, from: origin.plugin, caster: caster,
            name: coordinator.caster?.spellbook.record(origin.source.record)?.displayName ?? ""
        ).with(entries)
        payload.isDualCast = isDualCast
        var event = SpellHitEvent(
            hit: SpellHit(payload: payload, targets: [SpellHitTarget(key: caster)]),
            links: runtime.effects.hitEffectLinks(of: payload)
        )
        event.unseen[caster] = runtime.lastApplication.unseen
        if event.showsAnything {
            coordinator.pendingCommands.append(.spellHit(event))
        }
    }

    /// The image-space modifier of the costliest effect, once for each cast of the player.
    func startCastModifier(of spell: ReferenceKey) {
        guard
            let record = coordinator.caster?.spellbook.spells.spell(key: spell),
            let main = coordinator.effects?.effects
                .hitEffectLinks(of: record.payload(caster: .player)).first(where: \.isMain),
            let modifier = main.imageSpaceModifier
        else { return }
        coordinator.pendingCommands.append(.castModifier(modifier, plugin: main.plugin))
    }
}

extension MagicCoordinator.ArchetypeActions {
    /// The looks of the spell effects that woke since the last call.
    func showWoken() {
        guard var runtime = coordinator.effects, !runtime.woken.isEmpty else { return }
        let woken = runtime.woken
        runtime.woken = []
        coordinator.effects = runtime
        for (effect, holder) in woken {
            show(effect, on: holder)
        }
    }

    /// After a load the persisting looks of the running spell effects start again.
    func showLoaded(on holder: ActorValueHolder) {
        for effect in coordinator.effects?.active(on: holder) ?? [] where !effect.isSuspended {
            show(effect, on: holder, onlyPersisting: true)
        }
    }

    private func show(
        _ effect: ActiveEffect, on holder: ActorValueHolder, onlyPersisting: Bool = false
    ) {
        guard
            effect.source.kind == .spell, let store = coordinator.effects?.effects,
            let resolved = store.effect(key: effect.effect),
            let links = store.hitEffectLinks(
                of: resolved, reach: (0, 0), dualCast: effect.wasDualCast
            ),
            links.persists || !onlyPersisting
        else { return }
        let payload = SpellPayload(
            shown: effect.source.record, from: resolved.sourcePlugin,
            caster: effect.caster ?? holder.key,
            name: coordinator.caster?.spellbook.record(effect.source.record)?.displayName ?? ""
        )
        coordinator.pendingCommands.append(.spellHit(SpellHitEvent(
            hit: SpellHit(payload: payload, targets: [SpellHitTarget(key: holder.key)]),
            links: [links]
        )))
    }
}
