// The condition state of an actor outside the loaded cells. A condition can run on a fixed
// reference or a quest alias, and that actor can be anywhere
// (docs/skyrim/scripting/condition-functions.md).

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// Reads an actor that no loaded cell holds, from its records and its saved changes.
@MainActor
struct UnloadedActorStates {
    let game: any RuntimeStateWorldHost
    let inventoryFacts: RuntimeStateInventoryFactsAdapter

    /// Nil when the key names no placed actor. An actor without a body has nothing drawn,
    /// and its graph's injured state is gone
    /// (docs/skyrim/scripting/condition-functions-unloaded.md).
    func state(of key: ReferenceKey, values: any ActorValueRuntimePort) -> ActorConditionState? {
        guard let actor = UnloadedActor(key: key, streamer: game.streamer) else { return nil }
        let death = game.worldState.component(ActorDeathState.self, for: key)
        var state = ActorConditionReads(game: game, inventoryFacts: inventoryFacts)
            .actorConditionState(
                holder: actor.holder, values: values, isDead: death?.isDead ?? actor.startsDead
            )
        state.weaponDrawState = .sheathed
        state.leftHandOut = .nothing
        state.injuredHealthPercent = 0
        state.isSneaking = false
        keepStoredMarks(of: key, in: &state)
        return state
    }

    /// Only a loaded actor renews its marks, and a script's ghost setting counts again when
    /// the actor is loaded.
    private func keepStoredMarks(of key: ReferenceKey, in state: inout ActorConditionState) {
        let stored = game.scripts.bridge?.scriptedState(of: key)
        if stored?.flag(ScriptedStateName.ghost) != nil {
            state.recordFlags?.remove(.ghost)
        }
        state.recordFlags?.subtract([.essential, .protected])
        if stored?.flag(ScriptedStateName.essentialMark) == true {
            state.recordFlags?.insert(.essential)
        }
        if stored?.flag(ScriptedStateName.protectedMark) == true {
            state.recordFlags?.insert(.protected)
        }
    }
}

/// An actor of the plugins whose cell is not loaded.
@MainActor
struct UnloadedActor {
    let holder: ActorValueHolder
    let startsDead: Bool

    init?(key: ReferenceKey, streamer: any CellStreamerPort) {
        let placement = streamer.pluginPlacement(of: key)
        guard let placement, let actor = placement.entry.placedActor else { return nil }
        holder = ActorValueHolder(
            key: key, subject: .actor(base: actor.base), cell: placement.home
        )
        startsDead = actor.startsDead
    }

    /// Its spell list stays. Its effects ended and its chosen spells were cleared with its body.
    func magic(in port: any MagicPort) -> MagicConditionState? {
        guard let spellbook = port.caster?.spellbook else { return nil }
        return MagicConditionState(knownSpells: Set(spellbook.state(of: holder).known))
    }
}
