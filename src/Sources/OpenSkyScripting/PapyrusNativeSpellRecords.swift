// Spell record reads and the art preload hints. `Spell.IsHostile`
// reads the hostile flag of the spell's effects, as a cast does.
// `Spell.Preload` and `Spell.Unload` count the requests for a spell's art.

import Foundation
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.SpellRecordsNatives {
    static func installSpellRecords(into registry: inout PapyrusNativeRegistry) {
        scriptState("Spell", "IsHostile", into: &registry) { call, bridge, spell in
            guard let record = bridge.natives.magic.casterRuntime?()?.spellbookAccess.record(spell)
            else {
                return noObject(call, "IsHostile needs a resolved spell")
            }
            return .returned(.boolean(record.payload(caster: .player).isHostile))
        }
        for (name, holds) in [("Preload", true), ("Unload", false)] {
            scriptState("Spell", name, into: &registry) { _, bridge, spell in
                bridge.natives.magic.holdSpellArt?(spell, holds)
                return .returned(.none)
            }
        }
    }
}
