// App side of the refused activations: it gathers the target's and the player's state for
// `ActivationRefusalRule`, shows the notice of the few refusals that have one, and plays the
// failed sound.
// See docs/skyrim/world/interaction.md#refused-activations.

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyRendering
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

/// What the failed sound of the use key needs from the session.
@MainActor
public protocol ActivationFailedSoundHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var inventory: any InventoryPort { get }
}

/// Where the fades of the bodies are.
@MainActor
public protocol ActivationBodyFadeHost: AnyObject, SendableMetatype {
    var gameSession: (any GameSessionPort)? { get }
}

public final class ActivationRefusalWorldAdapter {
    public typealias Host = ActivationBodyFadeHost & ActivationFailedSoundHost
        & ActivationRefusalWorldHost

    public let game: any Host

    public init(game: any Host) {
        self.game = game
    }

    /// A failed press of the use key. Nil had no target.
    func soundFailedPress(_ event: ActivationRefusalEvent?) {
        if let event {
            guard
                ActivationRefusalRule.playsFailedSound(
                    event.refusal, on: event.target.interaction
                )
            else { return }
        }
        playFailedSound()
    }

    /// `NASD`, also for a door that leads nowhere.
    public func playFailedSound() {
        guard
            let sounds = game.inventory.runtime?.inventory.baselines.items.soundDefaults,
            let sound = sounds.noActivation
        else { return }
        game.audio.soundDirector?.playInterfaceSound(formID: sound)
    }

    func facts(for target: InteractionTarget) -> ActivationFacts {
        let interaction = target.interaction
        guard let entry = game.streamer.referenceEntry(formID: interaction.reference) else {
            return ActivationFacts()
        }
        let key = entry.key
        let reads = ActivationStateReads(game: game)
        if interaction.action == .talk {
            return ActivationFacts(actor: reads.actorState(of: entry))
        }
        if entry.placedActor != nil {
            return ActivationFacts(actor: reads.bodyState(of: entry))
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
    let game: any ActivationRefusalWorldAdapter.Host

    /// What also holds up the search of a dead body.
    func bodyState(of entry: RuntimeReferenceEntry) -> ActorActivationState {
        var state = ActorActivationState()
        state.lineEndRuns = game.scripts.bridge?.isLineEndRunning == true
        if let poses = game.gameSession?.instancePoses {
            let body = entry.formID.rawValue
            state.isFading = poses.bodyFades[body] != nil || poses.fades[body] != nil
        }
        return state
    }

    func actorState(of entry: RuntimeReferenceEntry) -> ActorActivationState {
        let key = entry.key
        var state = bodyState(of: entry)
        let scripted = game.scripts.bridge?.scriptedState(of: key)
        state.sceneBlocks = game.scenes.blocksActivation(of: key)
        state.isUnconscious = scripted?.flag(ScriptedStateName.unconscious) == true
        state.isParalysed = game.magic.archetypeActions.influence(of: key).isParalysed
        state.isFleeing = game.combat.loop?.actionFacts(of: key)?.isFleeing == true
        state.fightsPlayersGroup = fightsPlayersGroup(key)
        state.isMount = game.mountWorld.promptLabel(for: key) != nil
        state.isInCombat = game.actorWorld.isInCombat(key)
        state.isBleedingOut = game.ragdoll.isDownedEssential(key)
        state.isChangingSeat = switch game.idles.furnitureResolution.uses[key]?.sitState {
        case .loading, .readyToSit, .readyToStand: true
        case .sitting, .notSitting, nil: false
        }
        state.isReanimated = game.magic.reanimatedActors.contains(key)
        state.isCommanded = game.combat.loop?.commanders[key] != nil
        return state
    }

    private func fightsPlayersGroup(_ key: ReferenceKey) -> Bool {
        guard let loop = game.combat.loop, let foe = loop.targets[key] else {
            return false
        }
        return foe == .player || loop.commanders[foe] == .player || game.scripts.bridge?
            .scriptedState(of: foe).flag(ScriptedStateName.playerTeammate) == true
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
