// An actor's `ACBS` flags as the game reads them now: the record, then what scripts
// and running quest aliases changed (ActorFlagOverrides). Death, the HUD, conditions,
// and natives all read this one answer. See docs/skyrim/scripting/papyrus-script-state.md.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.ActorValueCalls {
    static let playerBase = FormID(0x7)

    /// The flags, or nil when the actor is not known. `record` replaces the base's own
    /// flags, such as a leveled actor's rolled template; a base with neither has none.
    public func actorFlags(
        of key: ReferenceKey, record: ActorBase.Flags? = nil
    ) -> ActorBase.Flags? {
        guard let base = bridge.baseObject(of: key) else { return nil }
        let flags = record ?? bridge.menus?.recordFlags(ofBase: base) ?? []
        let now = actorFlagOverrides(of: key, base: base).applied(to: flags)
        return isRaised(key) ? now.subtracting([.essential, .protected]) : now
    }

    /// A living actor whose first death is over was raised, and any killer can kill it
    /// (docs/skyrim/magic/raising-a-corpse.md#the-second-death).
    private func isRaised(_ key: ReferenceKey) -> Bool {
        bridge.scriptedState(of: key).flag(ScriptedStateName.deathHandled) == true
            && bridge.worldState.component(ActorDeathState.self, for: key)?.isDead != true
    }

    public func actorFlagOverrides(of key: ReferenceKey, base: FormID) -> ActorFlagOverrides {
        var overrides = ActorFlagOverrides()
        let own = bridge.scriptedState(of: key)
        overrides.script(.ghost, own.flag(ScriptedStateName.ghost))
        overrides.script(
            .notShowOnStealthMeter, own.flag(ScriptedStateName.notShowOnStealthMeter)
        )
        // A change to the temporary base of a leveled actor comes before one to its record.
        let bases = [
            bridge.worldState.component(TemporaryActorBase.self, for: key)?.base,
            bridge.referenceKey(forFormID: base)
        ].compactMap(\.self).map { bridge.scriptedState(of: $0) }
        let baseFlags: [(ActorBase.Flags, String)] = [
            (.essential, ScriptedStateName.essential), (.protected, ScriptedStateName.protected),
            (.invulnerable, ScriptedStateName.invulnerable)
        ]
        for (flag, name) in baseFlags {
            overrides.script(flag, bases.compactMap { $0.flag(name) }.first)
        }
        let aliasFlags = bridge.questRuntime?.aliasResolution().aliasFlags(holding: key) ?? []
        if aliasFlags.contains(.essential) {
            overrides.fromAliases.insert(.essential)
        }
        if aliasFlags.contains(.protected) {
            overrides.fromAliases.insert(.protected)
        }
        return overrides
    }
}
