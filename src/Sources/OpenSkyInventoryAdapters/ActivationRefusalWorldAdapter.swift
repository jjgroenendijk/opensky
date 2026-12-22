// App side of the refused activations: it gathers the target's and the player's state for
// `ActivationRefusalRule` and shows the notice of the few refusals that have one.
// See docs/skyrim/world/interaction.md#refused-activations.

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `ActivationRefusalWorldAdapter` reads from the session.
@MainActor
public protocol ActivationRefusalWorldHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var furniture: any FurniturePort { get }
    var hud: any HUDPort { get }
    var idles: any IdlePort { get }
    var magic: any MagicPort { get }
    var mapWorld: any MapWorldPort { get }
    var mountWorld: any MountWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var scenes: any ScenePort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

public final class ActivationRefusalWorldAdapter {
    public let game: any ActivationRefusalWorldHost

    public init(game: any ActivationRefusalWorldHost) {
        self.game = game
    }

    /// The checks before the object's own use, and so before its lock. "Parent Activate
    /// Only" comes first; its press sends no `OnActivate`, a blocked one does.
    func refusalBeforeUse(of target: InteractionTarget) -> ActivationRefusal? {
        let interaction = target.interaction
        if interaction.parentActivateOnly {
            return .inert
        }
        guard
            let key = game.streamer.referenceEntry(formID: interaction.reference)?.key,
            game.scripts.bridge?.scriptedState(of: key)
                .flag(ScriptedStateName.activationBlocked) == true
        else { return nil }
        return .blocked
    }

    func facts(for target: InteractionTarget) -> ActivationFacts {
        let interaction = target.interaction
        guard let key = game.streamer.referenceEntry(formID: interaction.reference)?.key else {
            return ActivationFacts()
        }
        let reads = ActivationStateReads(game: game)
        if interaction.action == .talk {
            return ActivationFacts(actor: reads.actorState(of: key))
        }
        let isFurniture = !interaction.seats.isEmpty || interaction.station != nil
            || interaction.isBed
        return ActivationFacts(
            furniture: isFurniture ? reads.furnitureState(of: key, interaction: interaction) : nil
        )
    }
}

/// The state of an actor or a piece of furniture that decides whether it refuses a press.
struct ActivationStateReads {
    let game: any ActivationRefusalWorldHost

    func actorState(of key: ReferenceKey) -> ActorActivationState {
        var state = ActorActivationState()
        let scripted = game.scripts.bridge?.scriptedState(of: key)
        state.sceneBlocks = game.scenes.blocksActivation(of: key)
        state.isUnconscious = scripted?.flag(ScriptedStateName.unconscious) == true
        state.isParalysed = game.magic.archetypeActions.influence(of: key).isParalysed
        state.isFleeing = game.combat.loop?.actionFacts(of: key)?.isFleeing == true
        state.isMount = game.mountWorld.promptLabel(for: key) != nil
        state.isInCombat = game.actorWorld.isInCombat(key)
        state.isBleedingOut = game.ragdoll.isDownedEssential(key)
        state.isChangingSeat = switch game.idles.furnitureResolution.uses[key]?.sitState {
        case .loading, .readyToSit, .readyToStand: true
        case .sitting, .notSitting, nil: false
        }
        state.isReanimated = game.magic.reanimatedActors.contains(key)
        return state
    }

    func furnitureState(
        of key: ReferenceKey, interaction: PlacedInteraction
    ) -> FurnitureActivationState {
        var state = FurnitureActivationState()
        state.isBed = interaction.isBed
        state.isFull = game.furniture.isFull(key, seats: interaction.seats)
        state.playerIsSeated = game.furniture.occupancies[.player] != nil
        state.playerInCombat = game.actorWorld.isInCombat(.player)
        return state
    }
}
