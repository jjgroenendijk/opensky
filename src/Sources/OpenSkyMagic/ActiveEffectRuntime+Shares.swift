// Effects that share one actor value: the strongest Peak Value Modifier of a group acts while
// the others wait, and Calm and Frenzy each hold a share of Aggression.
// See docs/skyrim/magic/active-effects.md and docs/skyrim/magic/archetypes.md.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

nonisolated extension MagicArchetypeRule {
    static let aggressionActorValue: Int32 = 0

    /// The Aggression an influence takes its target to, or nil for one that leaves it.
    var wantedAggression: Float? {
        switch self {
        case .influence(.calm): -1
        case .influence(.frenzy): 3
        default: nil
        }
    }
}

extension ActiveEffectRuntime {
    /// Whether `effect` holds a part of its actor values while it runs.
    func holdsSlot(_ effect: ActiveEffect) -> Bool {
        effect.mode.ownsModifierSlot || rule(of: effect)?.wantedAggression != nil
    }

    /// What Calm or Frenzy adds to Aggression as it starts: the wanted value less the value
    /// at that moment. Nil for any other effect or value.
    func aggressionShare(
        of effect: ActiveEffect, at index: Int32, on target: ActorValueHolder
    ) -> Float? {
        guard
            index == MagicArchetypeRule.aggressionActorValue,
            let wanted = rule(of: effect)?.wantedAggression
        else { return nil }
        return wanted - (values.value(at: index, on: target) ?? 0)
    }

    /// Gives each group's value to its strongest effect and takes it from the others, which
    /// stay on the actor and act again when the strongest ends.
    mutating func settlePeaks(on holder: ActorValueHolder) {
        let state = state(of: holder)
        guard state.effects.contains(where: { $0.stackKeyword != nil }) else { return }
        let waiting = state.outrankedPeaks
        let peaks = state.effects.filter {
            $0.stackKeyword != nil && !$0.isSuspended && $0.mode.ownsModifierSlot
        }
        var changed: [ActiveEffect] = []
        // The stronger claims first, so a held maximum never dips between the two.
        for effect in peaks where !waiting.contains(effect.sequence) {
            guard effect.values.allSatisfy({ $0.applied == 0 }) else { continue }
            changed.append(effect.owningModifiers(claim(effect, on: holder)))
        }
        for effect in peaks where waiting.contains(effect.sequence) {
            guard effect.values.contains(where: { $0.applied != 0 }) else { continue }
            release([effect], on: holder)
            changed.append(effect.owningModifiers(
                Dictionary(effect.values.map { ($0.index, 0) }) { first, _ in first }
            ))
            tally.notePeakStackResolved()
        }
        guard !changed.isEmpty else { return }
        write(self.state(of: holder).replacing(changed), for: holder)
    }

    /// The same spell by the same caster replaces its older cast. An entry of the cast in
    /// progress stays.
    mutating func replaceEarlierCast(
        of application: MagicEffectApplication,
        from origin: (source: ActiveEffectSource, caster: ReferenceKey?),
        on target: ActorValueHolder
    ) {
        let first = lastApplication.firstSequence
        dispel(on: target) {
            $0.sequence < first && $0.source == origin.source && $0.caster == origin.caster
                && $0.effect == application.effect
        }
    }
}
