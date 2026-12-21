// Reads and writes of `ScriptedReferenceState`, the flags and links a script set on a
// form that no other runtime holds. See docs/skyrim/scripting/papyrus-script-state.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.ScriptState {
    public func scriptedState(of key: ReferenceKey) -> ScriptedReferenceState {
        bridge.worldState
            .component(ScriptedReferenceState.self, for: key) ?? ScriptedReferenceState()
    }

    /// Every form's script state, for the conditions. Rebuilt only after a state write.
    public func scriptedStateResolution() -> ScriptedStateConditionResolution {
        let store = bridge.worldState
        return store.derived(ScriptedStateConditionResolution.self, from: bridge) {
            var states: [ReferenceKey: ScriptedReferenceState] = [:]
            for key in store.sortedDirtyKeys() {
                states[key] = store.component(ScriptedReferenceState.self, for: key)
            }
            var equipped: [ReferenceKey: ReferenceKey] = [:]
            for entry in bridge.ports.references?.residentActorEntries() ?? [] {
                equipped[entry.key] = equippedShout(of: entry.key)
            }
            return ScriptedStateConditionResolution(states: states, equippedShouts: equipped)
        }
    }

    /// Records what a member of `faction` makes of a member of `other`, then hands every
    /// scripted reaction to the faction runtime.
    public func setFactionReaction(
        _ reaction: ActorReaction, of faction: ReferenceKey, toward other: ReferenceKey,
        reset: FactionReactionReset
    ) {
        let name = Self.factionReactionPrefix + "\(other)"
        updateScriptedState(of: faction) { state in
            state.setForm(name, other)
            state.setValue(name, Float(reaction.rawValue))
        }
        bridge.natives.faction.reactionsChanged(scriptedFactionReactions(), reset)
    }

    /// Hands the stored reactions to `reactionsChanged` after a load.
    public func publishFactionReactions() {
        bridge.natives.faction.reactionsChanged(scriptedFactionReactions(), .everyActor)
    }

    public func scriptedFactionReactions() -> [FactionReactionOverride] {
        var reactions: [FactionReactionOverride] = []
        for key in bridge.worldState.sortedDirtyKeys() {
            guard let state = bridge.worldState.component(ScriptedReferenceState.self, for: key)
            else {
                continue
            }
            for (name, other) in state.forms.sorted(by: { $0.key < $1.key })
                where name.hasPrefix(Self.factionReactionPrefix)
            {
                guard
                    let raw = state.value(name).flatMap({ UInt8(exactly: $0) }),
                    let reaction = ActorReaction(rawValue: raw)
                else { continue }
                reactions.append(FactionReactionOverride(
                    from: key,
                    toward: other,
                    reaction: reaction
                ))
            }
        }
        return reactions
    }

    private static let factionReactionPrefix = "factionreaction:"

    /// Applies `change` to the state of `key`. An empty result is stored as no component.
    public func updateScriptedState(
        of key: ReferenceKey, _ change: (inout ScriptedReferenceState) -> Void
    ) {
        var state = scriptedState(of: key)
        change(&state)
        if state.isEmpty {
            bridge.worldState.reset(.scriptedState, for: key)
        } else {
            bridge.worldState.set(state, for: key, in: bridge.cellLocation(of: key))
        }
    }

    /// The plugin entries of a form list, then the forms a script added with `AddForm`.
    public func formListEntries(of key: ReferenceKey) -> [ReferenceKey?]? {
        let added = scriptedState(of: key).addedForms.map { Optional($0) }
        guard let entries = bridge.formLists.pluginFormListEntries(of: key) else {
            return added.isEmpty ? nil : added
        }
        return entries + added
    }

    func isActivationBlocked(_ key: ReferenceKey) -> Bool {
        scriptedState(of: key).flag(PapyrusWorldStateBridge.activationBlockedName) == true
    }
}
