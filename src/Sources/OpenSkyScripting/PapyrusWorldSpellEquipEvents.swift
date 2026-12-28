// The equip events of spells, powers, and shouts, from the same journal as those of items
// (docs/skyrim/scripting/papyrus-spell-natives.md#equipping).

import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState

/// What one write took from the hands and the voice slot of an actor, and what it put there.
nonisolated struct SpellEquipChange: Equatable, Sendable {
    var unequipped: [ReferenceKey] = []
    var equipped: [ReferenceKey] = []

    /// Nil when the write is about something else.
    init?(_ entry: WorldStateJournalEntry) {
        switch entry.kind {
        case .spellbook:
            let old = entry.oldValue.flatMap(SpellbookState.init(erased:))
            let new = entry.newValue.flatMap(SpellbookState.init(erased:))
            note(old?.rightHand, new?.rightHand)
            note(old?.leftHand, new?.leftHand)
        case .scriptedState:
            let old = entry.oldValue.flatMap(ScriptedReferenceState.init(erased:))
            let new = entry.newValue.flatMap(ScriptedReferenceState.init(erased:))
            for name in [ScriptedStateName.equippedShout, ScriptedStateName.equippedPower] {
                note(old?.form(name), new?.form(name))
            }
        default:
            return nil
        }
        guard !unequipped.isEmpty || !equipped.isEmpty else { return nil }
    }

    /// A spell in both hands counts once.
    private mutating func note(_ old: ReferenceKey?, _ new: ReferenceKey?) {
        guard old != new else { return }
        if let old, !unequipped.contains(old) {
            unequipped.append(old)
        }
        if let new, !equipped.contains(new) {
            equipped.append(new)
        }
    }
}
