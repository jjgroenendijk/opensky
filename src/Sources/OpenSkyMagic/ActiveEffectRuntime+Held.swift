// A held concentration spell keeps one effect alive on its target: each hit renews it
// instead of adding another. See docs/skyrim/magic/held-spells.md.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

nonisolated extension HeldEntry {
    /// Numbers `entries`: equal ones share a place, others with the same magic effect and
    /// area count up. Perks and resistances scale a magnitude but keep the order.
    static func numbering(_ entries: [MagicItemEffect]) -> [HeldEntry] {
        var numbered: [(entry: MagicItemEffect, mark: HeldEntry)] = []
        for entry in entries {
            let alike = numbered.filter {
                $0.entry.effect == entry.effect && $0.entry.area == entry.area
            }
            let mark = alike.first { $0.entry == entry }?.mark
                ?? HeldEntry(area: entry.area, place: (alike.map(\.mark.place).max() ?? -1) + 1)
            numbered.append((entry, mark))
        }
        return numbered.map(\.mark)
    }
}

/// Whose hit renews a running effect.
struct HeldEffectOrigin {
    let effect: ResolvedMagicEffect
    let source: ActiveEffectSource
    let caster: ReferenceKey?

    /// Whom the effect's conditions have as their target.
    func conditionTarget(on receiver: ActorValueHolder, isConstant: Bool) -> ReferenceKey? {
        source.conditionTarget(caster: caster, on: receiver, isConstant: isConstant)
    }
}

extension ActiveEffectSource {
    /// The caster, or the receiver for what an actor drinks, wears, or has by itself. Nobody
    /// for a trap and for a spell that an object casts.
    func conditionTarget(
        caster: ReferenceKey?, on receiver: ActorValueHolder, isConstant: Bool
    ) -> ReferenceKey? {
        if let caster {
            return caster
        }
        return switch kind {
        case .potion, .ingredient, .ability, .equipAbility, .perk: receiver.key
        case .spell, .enchantment: isConstant ? receiver.key : nil
        }
    }
}

extension ActiveEffectRuntime {
    /// The archetypes whose effects from two hands are two effects.
    private static let handCounts: Set<MagicEffectArchetype> = [
        .valueModifier, .dualValueModifier, .peakValueModifier, .accumulateMagnitude, .absorb,
        .paralysis, .grabActor
    ]

    /// The held side of each entry that is applied now, all nil for any other source.
    func heldMarks(of entries: [MagicItemEffect]) -> [HeldEffect?] {
        guard let cast = application.held else {
            return Array(repeating: nil, count: entries.count)
        }
        return HeldEntry.numbering(entries).map { entry in
            let end: HeldEffectEnd = switch cast.bound {
            case .time: .time
            case .cast: .cast
            case .castInArea where entry.area == 0: .cast
            case .castInReach, .castInArea:
                .castInReach(MagicAreaSettings.documentedDefaults.radius(ofArea: entry.area))
            }
            return HeldEffect(entry: entry, hand: cast.hand, end: end)
        }
    }

    /// Renews the running effect of the same spell, caster, and entry on `target`. The outer
    /// nil means that none runs, so this hit is a first landing. The inner nil is a hit that
    /// the magic effect's own conditions refuse.
    mutating func renew(
        _ mark: HeldEffect,
        by origin: HeldEffectOrigin,
        entry: MagicItemEffect,
        on target: ActorValueHolder
    ) -> ActiveEffect?? {
        let key = ReferenceKey(resolved: origin.effect.id)
        let countsHand = (origin.effect.effect.data?.archetype).map(Self.handCounts.contains)
            ?? false
        let running = active(on: target).first { effect in
            guard let held = effect.held else { return false }
            return effect.effect == key && effect.source == origin.source
                && effect.caster == origin.caster && held.entry == mark.entry
                && (!countsHand || held.hand == mark.hand)
        }
        guard let running else { return nil }
        let accepted = allows(
            origin.effect.effect.conditions, on: target,
            from: origin.conditionTarget(on: target, isConstant: false)
        )
        var renewed = running.renewed(accepted: accepted)
        if accepted {
            renewed = matchingDualCast(renewed, recovers: recovers(origin.effect))
            lastApplication.renew(key)
            tally.noteApplied()
            noteHit(by: origin, entry: entry, on: target)
        } else {
            tally.noteEffectConditionSkipped()
            lastApplication.skip("effectConditions", of: key)
        }
        write(state(of: target).replacing([renewed]), for: target)
        return .some(accepted ? renewed : nil)
    }

    private func recovers(_ effect: ResolvedMagicEffect) -> Bool {
        effect.effect.data?.flags.contains(.recover) ?? false
    }

    /// A caster who changes between one hand and both changes the running magnitude, unless
    /// the effect recovers.
    private func matchingDualCast(_ effect: ActiveEffect, recovers: Bool) -> ActiveEffect {
        guard
            let factor = application.held?.dualFactor, factor > 0,
            effect.wasDualCast != application.isDualCast
        else { return effect }
        var changed = effect
        if !recovers {
            changed = effect.scalingMagnitudes(by: effect.wasDualCast ? 1 / factor : factor)
        }
        changed.wasDualCast = application.isDualCast
        return changed
    }

    /// The effects on `holder` whose cast ended or went out of reach.
    func abandoned(in state: ActiveEffectState, on holder: ActorValueHolder) -> Set<UInt64> {
        Set(state.effects.filter { $0.endsWithCast && !castGoesOn($0, holder) }.map(\.sequence))
    }

    /// One-time damage to a value other than Health takes at most what is left, and a taper
    /// goes on from that. An entry with its own conditions is not cut.
    func cuttingOneTimeDamage(
        of application: MagicEffectApplication, isConditional: Bool, on target: ActorValueHolder
    ) -> MagicEffectApplication {
        guard
            application.hitsAtOnce, application.mode == .perSecond, application.isDetrimental,
            !isConditional
        else { return application }
        let health = ActorValueIdentity.index(named: "Health")
        var cut = application
        cut.values = application.values.map { value in
            guard
                value.index != health, let left = values.value(at: value.index, on: target),
                left < value.magnitude
            else { return value }
            return ActiveEffectValue(index: value.index, magnitude: left)
        }
        return cut
    }
}
