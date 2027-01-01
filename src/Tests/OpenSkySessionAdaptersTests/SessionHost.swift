// One host for every Session adapter part, each port a generated fake.

import Foundation
import OpenSkyAudio
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkySessionAdapters
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface

@MainActor
final class SessionHost: AudioListenerHost, AudioMixHost, AudioWorldHost,
    RuntimeStateActorResetHost,
    RuntimeStateConditionReadsHost, RuntimeStateGamePackagesHost,
    RuntimeStateInventoryFactsHost, RuntimeStateLiveSeamsHost, RuntimeStateReferenceMotionHost,
    RuntimeStateSurroundingsHost,
    RuntimeStateRunningStateHost, RuntimeStateSaveContentsHost,
    RuntimeStateSessionClockHost, RuntimeStateSessionLoadHost,
    RuntimeStateWorldHost, SaveGameWorldHost, SaveRefusalHost, SkyrimSaveExportHost,
    SkyrimSaveImportHost
{
    let fakeActorGraphWorld = FakeActorGraphWorldPort()
    let fakeActorValues = FakeActorValuePort()
    let fakeActorWorld = FakeActorWorldPort()
    let fakeAiWorld = FakeAIWorldPort()
    let fakeAudio = FakeAudioPort()
    let fakeObjectAnimationWorld = FakeObjectAnimationWorldPort()
    let fakeCinematicCamera = FakeCinematicCameraPort()
    let fakeCombat = FakeCombatPort()
    let fakeCombatWorld = FakeCombatWorldPort()
    let fakeControllerRumble = FakeControllerRumblePort()
    let fakeCrime = FakeCrimePort()
    /// The live seams and the social readout read the dialogue mode timers.
    let fakeDialogue: FakeDialoguePort = {
        let fake = FakeDialoguePort()
        fake.dialogueMode = DialogueModeState()
        fake.speech = ActorSpeechMemory()
        return fake
    }()

    let fakeDialogueMenu = FakeDialogueMenuPort()
    let fakeDialogueWorld = FakeDialogueWorldPort()
    let fakeDragonFlight = FakeDragonFlightPort()
    let fakeDragonFlightWorld = FakeDragonFlightWorldPort()
    let fakeEffects = FakeEffectsPort()
    let fakeEffectsWorld = FakeEffectsWorldPort()
    let fakeFactions = FakeFactionPort()
    let fakeHud = FakeHUDPort()
    /// The save refusals ask what furniture the player uses.
    let fakeIdleWorld: FakeIdleWorldPort = {
        let idles = FakeIdlePort()
        idles.furnitureResolution = .empty
        let fake = FakeIdleWorldPort()
        fake.idles = idles
        return fake
    }()

    let fakeNodeControllers: FakeNodeControllerPort = {
        let fake = FakeNodeControllerPort()
        fake.savedSequencesResult = [:]
        return fake
    }()

    let fakeInventory = FakeInventoryPort()
    let fakeLoadingScreens = FakeLoadingScreenPort()
    let fakeMagic = FakeMagicPort()
    /// A save reads the social state, so the fake starts with an empty one.
    let fakeStoryManager: FakeStoryManagerPort = {
        let manager = FakeStoryManagerPort()
        manager.social.stateValue = SocialState()
        return manager
    }()

    let fakeStoryWorld = FakeStoryWorldPort()
    let fakeMapMenu = FakeMapMenuPort()
    let fakeMapWorld = FakeMapWorldPort()
    let fakeMenuMode: FakeMenuModePort = {
        let fake = FakeMenuModePort()
        fake.stack = MenuStack()
        return fake
    }()

    let fakeMenuWorld = FakeMenuWorldPort()
    let fakeMessages = FakeMessageCoordinatorPort()
    let fakeMounts: FakeMountPort = {
        let fake = FakeMountPort()
        fake.phase = .none
        return fake
    }()

    let fakeMountWorld = FakeMountWorldPort()
    let fakePackages = FakePackagePort()
    let fakePerception = FakePerceptionPort()
    let fakePerks = FakePerkPort()
    let fakePlayer = FakePlayerPort()
    let fakePlayerSettings = FakePlayerSettingsPort()
    let fakeProgression = FakeProgressionPort()
    let fakeQuestNotices = FakeQuestNoticePort()
    let fakeRagdoll: FakeRagdollPort = {
        let fake = FakeRagdollPort()
        fake.playerDeath.phase = .alive
        return fake
    }()

    let fakeRuntimeState = FakeRuntimeStatePort()
    /// A save names its place from the condition data, so it starts empty.
    let fakeRuntimeStateWorld = {
        let port = FakeRuntimeStateWorldPort()
        port.conditionDataResult = .empty
        return port
    }()

    let fakeScenes = FakeScenePort()
    let fakeScripts = FakeScriptPort()
    let fakeStreamer = FakeCellStreamerPort()
    let fakeVehicleWorld = FakeVehicleWorldPort()
    let fakeWorldState = FakeWorldStateStorePort()
    var audioFileSystem: (any GameFileSource)?
    var gameSession: (any GameSessionPort)?
    var renderer: (any RendererPort)?
    var soundMixTimings = SoundMixTimings()
    var exportDate = Date(timeIntervalSinceReferenceDate: 0)
    var sessionRecords: (any SessionRecordsPort)?
    private(set) var startedAudioCount = 0

    var actorGraphWorld: any ActorGraphWorldPort {
        fakeActorGraphWorld
    }

    var actorValues: any ActorValuePort {
        fakeActorValues
    }

    var actorWorld: any ActorWorldPort {
        fakeActorWorld
    }

    var aiWorld: any AIWorldPort {
        fakeAiWorld
    }

    var objectAnimationWorld: any ObjectAnimationWorldPort {
        fakeObjectAnimationWorld
    }

    var audio: any AudioPort {
        fakeAudio
    }

    var cinematicCamera: any CinematicCameraPort {
        fakeCinematicCamera
    }

    var combat: any CombatPort {
        fakeCombat
    }

    var combatWorld: any CombatWorldPort {
        fakeCombatWorld
    }

    var controllerRumble: any ControllerRumblePort {
        fakeControllerRumble
    }

    var crime: any CrimePort {
        fakeCrime
    }

    var dialogue: any DialoguePort {
        fakeDialogue
    }

    var dialogueMenu: any DialogueMenuPort {
        fakeDialogueMenu
    }

    var dialogueWorld: any DialogueWorldPort {
        fakeDialogueWorld
    }

    var dragonFlight: any DragonFlightPort {
        fakeDragonFlight
    }

    var dragonFlightWorld: any DragonFlightWorldPort {
        fakeDragonFlightWorld
    }

    var effects: any EffectsPort {
        fakeEffects
    }

    var effectsWorld: any EffectsWorldPort {
        fakeEffectsWorld
    }

    var factions: any FactionPort {
        fakeFactions
    }

    var hud: any HUDPort {
        fakeHud
    }

    var idleWorld: any IdleWorldPort {
        fakeIdleWorld
    }

    var storyManager: any StoryManagerPort {
        fakeStoryManager
    }

    var storyWorld: any StoryWorldPort {
        fakeStoryWorld
    }

    var inventory: any InventoryPort {
        fakeInventory
    }

    var loadingScreens: any LoadingScreenPort {
        fakeLoadingScreens
    }

    var magic: any MagicPort {
        fakeMagic
    }

    var mapMenu: any MapMenuPort {
        fakeMapMenu
    }

    var mapWorld: any MapWorldPort {
        fakeMapWorld
    }

    var menuMode: any MenuModePort {
        fakeMenuMode
    }

    var menuWorld: any MenuWorldPort {
        fakeMenuWorld
    }

    var messages: any MessageCoordinatorPort {
        fakeMessages
    }

    var mounts: any MountPort {
        fakeMounts
    }

    var mountWorld: any MountWorldPort {
        fakeMountWorld
    }

    var nodeControllers: any NodeControllerPort {
        fakeNodeControllers
    }

    var packages: any PackagePort {
        fakePackages
    }

    var perception: any PerceptionPort {
        fakePerception
    }

    var perks: any PerkPort {
        fakePerks
    }

    var player: any PlayerPort {
        fakePlayer
    }

    var playerSettings: any PlayerSettingsPort {
        fakePlayerSettings
    }

    var progression: any ProgressionPort {
        fakeProgression
    }

    var questNotices: any QuestNoticePort {
        fakeQuestNotices
    }

    var ragdoll: any RagdollPort {
        fakeRagdoll
    }

    var runtimeState: any RuntimeStatePort {
        fakeRuntimeState
    }

    var runtimeStateWorld: any RuntimeStateWorldPort {
        fakeRuntimeStateWorld
    }

    var scenes: any ScenePort {
        fakeScenes
    }

    var scripts: any ScriptPort {
        fakeScripts
    }

    var streamer: any CellStreamerPort {
        fakeStreamer
    }

    var vehicleWorld: any VehicleWorldPort {
        fakeVehicleWorld
    }

    var worldState: any WorldStateStorePort {
        fakeWorldState
    }

    func takeStartedAudio(_: StartedAudio) {
        startedAudioCount += 1
    }
}
