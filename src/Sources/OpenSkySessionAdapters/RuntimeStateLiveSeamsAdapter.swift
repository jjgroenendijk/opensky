import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldConditionFunctions
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `RuntimeStateLiveSeamsAdapter` reads from the session.
@MainActor
public protocol RuntimeStateLiveSeamsHost: AnyObject, SendableMetatype {
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var aiWorld: any AIWorldPort { get }
    var audio: any AudioPort { get }
    var combat: any CombatPort { get }
    var dialogue: any DialoguePort { get }
    var dialogueWorld: any DialogueWorldPort { get }
    var idleWorld: any IdleWorldPort { get }
    var inventory: any InventoryPort { get }
    var menuMode: any MenuModePort { get }
    var packages: any PackagePort { get }
    var scenes: any ScenePort { get }
    var scripts: any ScriptPort { get }
}

/// Part of `RuntimeStateWorldAdapter`, over its own narrow host.
public struct RuntimeStateLiveSeamsAdapter {
    public let game: any RuntimeStateLiveSeamsHost
    public let inventoryFacts: RuntimeStateInventoryFactsAdapter
    public let referenceMotion: RuntimeStateReferenceMotionAdapter
    public let surroundings: RuntimeStateSurroundingsAdapter
    public let gamePackages: RuntimeStateGamePackagesAdapter
}

extension RuntimeStateLiveSeamsAdapter {
    /// Every seam is built when a condition first reads it, so a context that tests a
    /// quest stage reads no script, inventory, or package state.
    public func addLiveSeams(to context: inout ConditionContext) {
        let references = context.references
        let aliases = context.aliases
        context.setDeferred { [game] in
            game.scripts.runtime?.scriptVariableResolution() ?? ScriptVariableResolution.empty
        }
        context.setDeferred { [game] in
            game.scripts.bridge?.scriptedStateResolution() ?? ScriptedStateConditionResolution.empty
        }
        context.setDeferred { [game] in game.scenes.conditionResolution(aliases: aliases) }
        context.setDeferred { [surroundings] in surroundings.weatherResolution() }
        context.setDeferred { [game] in game.idleWorld.idles.furnitureResolution }
        context.setDeferred { [game] in game.actorGraphWorld.graphVariableResolution() }
        addCombatSeams(to: &context)
        let magicSource = context
        context.setDeferred { [inventoryFacts] in
            inventoryFacts.inventoryResolution(context: magicSource) ?? .empty
        }
        context.setDeferred { [referenceMotion] in referenceMotion.referenceFacts(of: references) }
        context.setDeferred { [referenceMotion] in
            referenceMotion.motionResolution(references: references)
        }
        context.setDeferred { [referenceMotion] in
            referenceMotion.placeResolution(references: references)
        }
        referenceMotion.addMountSeams(to: &context)
        surroundings.addSeams(to: &context)
        context.setDeferred { [game] in
            MenuConditionResolution(
                isMenuOpen: game.menuMode.topMenu != nil,
                isLoading: game.menuMode.topMenu == MenuIdentifier.loadingMenu
            )
        }
        context.setDeferred { [game] in
            var resolution = DialogueResolution(
                speakerInDialogue: game.dialogue.conversationSpeaker
            )
            let speech = game.dialogue.speech
            resolution.speech = speech.speakers.reduce(into: [:]) { facts, speaker in
                let moment = game.audio.speechMoment(of: speaker)
                facts[speaker] = speech.facts(
                    of: speaker, saying: moment?.file, isTalking: moment?.isTalking == true
                )
            }
            resolution.voices = { [game] in game.dialogueWorld.voiceType(of: $0) }
            resolution.talkingActors = game.dialogue.dialogueMode.talkingActors
            return resolution
        }
        let actorSource = context
        context.setDeferred { packageResolution(in: actorSource) }
        context.setDeferred { [game] in
            ServicesConditionResolution { [game] actor in
                game.inventory.vendors?.offersServices(actor) ?? false
            }
        }
    }

    private func addCombatSeams(to context: inout ConditionContext) {
        context.setDeferred { [game] in
            FoeHelperResolution(helpers: game.combat.loop?.foeHelpers() ?? [:])
        }
        context.transform(CrimeConditionResolution.self) { [game] crime in
            let watches = (game.combat.loop?.aggroWatches ?? [:]).mapValues(\.warnings)
            let warnings = game.packages.trespassWarnings
            guard !warnings.isEmpty || !watches.isEmpty else { return crime }
            var crime = crime
            crime.situation?.note(guardWarnings: warnings, aggroWarnings: watches)
            return crime
        }
    }

    private func packageResolution(in context: ConditionContext) -> PackageConditionResolution {
        let own = game.packages.runtime?.conditionResolution { location, actor in
            game.aiWorld.isWithin(location, actor: actor)
        } ?? .empty
        return own.with(gameSteps: gamePackages.steps(in: context)) {
            context.actors.state(for: $0)?.isDead == true
        }
    }
}
