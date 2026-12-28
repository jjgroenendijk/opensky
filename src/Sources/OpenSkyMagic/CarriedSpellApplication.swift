// Carried spells: abilities, diseases, and addictions. Every entry lasts until something
// ends it, whatever its duration, so a zero-duration racial resistance holds.
// See docs/skyrim/magic/active-effects.md#effects-of-abilities.

import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyMagicInterface

@MainActor
public enum CarriedSpellApplication {
    /// Starts each carried spell of `spells` that has no live effect on `holder`. An effect
    /// whose conditions fail is live too.
    /// - Returns: how many effects it stored.
    @discardableResult
    public static func start(
        _ spells: [ResolvedSpell],
        on holder: ActorValueHolder,
        using runtime: inout ActiveEffectRuntime
    ) -> Int {
        var live = Set(runtime.state(of: holder).effects.map(\.source.record))
        var stored = 0
        for spell in spells.sorted(by: { $0.key < $1.key })
            where spell.spellType.isCarried && live.insert(spell.key).inserted
        {
            stored += runtime.apply(
                spell.record.effects,
                fromPlugin: spell.sourcePlugin,
                source: ActiveEffectSource(kind: .ability, record: spell.key),
                caster: holder.key,
                isConstant: true,
                on: holder
            ).count
        }
        return stored
    }
}
