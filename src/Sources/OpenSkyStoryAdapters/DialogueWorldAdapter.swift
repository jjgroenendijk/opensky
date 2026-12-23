// App side of `DialogueCoordinator`: wires the dialogue index and the Talk
// seams onto the streamer, and answers `DialogueWorld` from the session
// systems. The rules live in the coordinator (docs/opensky/core/coordinators.md).

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyConditions
public import OpenSkyDialogue
public import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
public import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `DialogueWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol DialogueWorldHost: AnyObject, SendableMetatype {
    var containerMenu: any ContainerMenuPort { get }
    var dialogueMenu: any DialogueMenuPort { get }
    var localizedStringsLoader: (() -> LocalizedStrings)? { get }
    var mountWorld: any MountWorldPort { get }
    var runtimeState: any RuntimeStatePort { get }
    var scripts: any ScriptPort { get }
}

/// Answers `DialogueWorld` from the session systems `game` owns.
/// Every host a `DialogueWorldAdapter` part reads, all one object.
public typealias DialogueWorldHosts = DialogueAimHost & DialogueBodiesHost &
    DialogueCameraFocusHost & DialogueOutcomesHost & DialogueSpeakersHost & DialogueWorldHost

public final class DialogueWorldAdapter {
    public let game: any DialogueWorldHost
    let voiceTypes = DialogueVoiceTypeCache()

    let hosts: any DialogueWorldHosts
    /// The player move count the last world step saw.
    var seenPlayerPlacements: Int?
    /// The speaker of the open conversation while it is a resident actor.
    var residentSpeaker: ReferenceKey?

    var cameraFocus: DialogueCameraFocusAdapter {
        DialogueCameraFocusAdapter(game: hosts)
    }

    public var speakers: DialogueSpeakersAdapter {
        DialogueSpeakersAdapter(
            game: hosts, voiceTypes: voiceTypes, bodies: DialogueBodiesAdapter(game: hosts)
        )
    }

    public var aim: DialogueAimAdapter {
        DialogueAimAdapter(game: hosts)
    }

    public var outcomes: DialogueOutcomesAdapter {
        DialogueOutcomesAdapter(game: hosts)
    }

    public init(game: some DialogueWorldHosts) {
        hosts = game
        self.game = game
    }
}

extension DialogueWorldAdapter: DialogueWorld {
    public func questStates() -> QuestResolution? {
        game.scripts.bridge?.questRuntime?.resolution()
    }

    public func questAliases() -> QuestAliasResolution {
        game.scripts.bridge?.questRuntime?.aliasResolution() ?? .empty
    }

    public func conditionContext() -> ConditionContext {
        var context = game.runtimeState.conditionContext()
        context.transform(DialogueResolution.self) { base in
            var resolution = DialogueResolution(
                voiceTypes: self.residentVoiceTypes(),
                speakerInDialogue: base.speakerInDialogue
            )
            resolution.speech = base.speech
            resolution.talkingActors = base.talkingActors
            return resolution
        }
        context.setDeferred { [outcomes] in outcomes.speechCheckResolution() }
        return context
    }

    public var fragments: (any DialogueFragmentDispatching)? {
        game.scripts.bridge?.dialogueFragments
    }

    public func loadStrings() -> LocalizedStrings? {
        game.localizedStringsLoader?()
    }
}

extension DialogueWorldAdapter: DialogueWorldPort {}
