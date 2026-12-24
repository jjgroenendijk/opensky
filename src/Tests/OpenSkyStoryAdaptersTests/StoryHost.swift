// One host for every Story adapter part, each port a generated fake.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyStoryAdapters
import simd

@MainActor
final class StoryHost: CrimeActorsHost, CrimeFactionsHost, CrimeJailHost, CrimeWorldHost,
    DialogueAimHost, DialogueBodiesHost, DialogueCameraFocusHost, DialogueOutcomesHost,
    DialogueSpeakersHost, DialogueWorldHost,
    MiscStatsDaysHost,
    StoryAmbientTalkHost, StoryPlayerActsHost, StoryCommentWitnessHost, StorySceneCastHost,
    StorySceneLinesHost,
    StorySceneFacingHost, StorySocialSearchHost,
    StoryConversationPairHost, StoryScriptedSayHost, StorySocialActsHost, StoryWorldHost,
    StoryPlayerDetectionHost,
    StoryVoiceFilesHost
{
    let fakeActorValues = FakeActorValuePort()
    let fakeActorWorld = FakeActorWorldPort()
    let fakeAiWorld = FakeAIWorldPort()
    let fakeAudio = FakeAudioPort()
    let fakeCombat = FakeCombatPort()
    let fakeContainerMenu = FakeContainerMenuPort()
    let fakeCrime = FakeCrimePort()
    let fakeDialogue: FakeDialoguePort = {
        let dialogue = FakeDialoguePort()
        dialogue.dialogueModeValue = DialogueModeState()
        return dialogue
    }()

    let fakeDialogueCamera = FakeDialogueCameraPort()
    let fakeDialogueMenu = FakeDialogueMenuPort()
    let fakeDialogueWorld = FakeDialogueWorldPort()
    let fakeFaceMorphs = FakeFaceMorphPort()
    let fakeFactions = FakeFactionPort()
    let fakeFurniture = FakeFurniturePort()
    let fakeRagdollWorld = FakeRagdollWorldPort()
    let fakeRagdoll = FakeRagdollPort()
    let fakeActorGraphWorld = FakeActorGraphWorldPort()
    let fakeFollowerCommandWorld = FakeFollowerCommandWorldPort()
    let fakeHeadTracking = FakeHeadTrackingPort()
    let fakeHud = FakeHUDPort()
    let fakeIdleWorld = FakeIdleWorldPort()
    let fakeIdles: FakeIdlePort = {
        let idles = FakeIdlePort()
        idles.furnitureResolutionValue = .empty
        return idles
    }()

    let fakeInventory = FakeInventoryPort()
    let fakeInventoryWorld = FakeInventoryWorldPort()
    let fakeMagic: FakeMagicPort = {
        let magic = FakeMagicPort()
        magic.archetypeActions.influenceResult = ActorMagicInfluence()
        return magic
    }()

    let fakeMapWorld = FakeMapWorldPort()
    let fakeMenuWorld = FakeMenuWorldPort()
    let fakeMountWorld = FakeMountWorldPort()
    let fakePackages = FakePackagePort()
    let fakePerception = FakePerceptionPort()
    let fakePerks = FakePerkPort()
    let fakePlayer = FakePlayerPort()
    let fakePlayerGrab: FakePlayerGrabPort = {
        let grab = FakePlayerGrabPort()
        grab.grabReadout = PlayerGrabReadout(isEnabled: true, phase: "idle")
        return grab
    }()

    let fakeProgression = FakeProgressionPort()
    let fakeRuntimeState = FakeRuntimeStatePort()
    let fakeScenes = FakeScenePort()
    let fakeScripts = FakeScriptPort()
    let fakeStoryManager = FakeStoryManagerPort()
    let fakeStoryWorld = FakeStoryWorldPort()
    let fakeStreamer = FakeCellStreamerPort()
    let fakeSubtitles = FakeSubtitlePort()
    let fakeVehicles = FakeVehiclePort()
    let fakeVehicleWorld = FakeVehicleWorldPort()
    let fakeWorldState = FakeWorldStateStorePort()
    var audioFileSystem: (any GameFileSource)?
    var gameSession: (any GameSessionPort)?
    var localizedStringsLoader: (() -> LocalizedStrings)?
    var renderer: (any RendererPort)?
    var worldRecords: (any WorldRecordsPort)?
    var combatRecords: (any CombatRecordsPort)?
    var playbacks: [ReferenceKey: FakeActorAnimationPlaybackPort] = [:]
    var poses: [ReferenceKey: [String: float4x4]] = [:]

    var vehicles: any VehiclePort {
        fakeVehicles
    }

    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)? {
        playbacks[key]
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

    var idleWorld: any IdleWorldPort {
        fakeIdleWorld
    }

    var audio: any AudioPort {
        fakeAudio
    }

    var combat: any CombatPort {
        fakeCombat
    }

    var containerMenu: any ContainerMenuPort {
        fakeContainerMenu
    }

    var crime: any CrimePort {
        fakeCrime
    }

    var dialogue: any DialoguePort {
        fakeDialogue
    }

    var dialogueCamera: any DialogueCameraPort {
        fakeDialogueCamera
    }

    var dialogueMenu: any DialogueMenuPort {
        fakeDialogueMenu
    }

    let fakeEffectsWorld = FakeEffectsWorldPort()

    var effectsWorld: any EffectsWorldPort {
        fakeEffectsWorld
    }

    var dialogueWorld: any DialogueWorldPort {
        fakeDialogueWorld
    }

    var faceMorphs: any FaceMorphPort {
        fakeFaceMorphs
    }

    var ragdoll: any RagdollPort {
        fakeRagdoll
    }

    var ragdollWorld: any RagdollWorldPort {
        fakeRagdollWorld
    }

    var factions: any FactionPort {
        fakeFactions
    }

    var followerCommandWorld: any FollowerCommandWorldPort {
        fakeFollowerCommandWorld
    }

    var headTracking: any HeadTrackingPort {
        fakeHeadTracking
    }

    var hud: any HUDPort {
        fakeHud
    }

    var idles: any IdlePort {
        fakeIdles
    }

    var inventory: any InventoryPort {
        fakeInventory
    }

    var inventoryWorld: any InventoryWorldPort {
        fakeInventoryWorld
    }

    var magic: any MagicPort {
        fakeMagic
    }

    var mapWorld: any MapWorldPort {
        fakeMapWorld
    }

    var mountWorld: any MountWorldPort {
        fakeMountWorld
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

    var playerGrab: any PlayerGrabPort {
        fakePlayerGrab
    }

    var player: any PlayerPort {
        fakePlayer
    }

    var progression: any ProgressionPort {
        fakeProgression
    }

    var runtimeState: any RuntimeStatePort {
        fakeRuntimeState
    }

    var scenes: any ScenePort {
        fakeScenes
    }

    var scripts: any ScriptPort {
        fakeScripts
    }

    var vehicleWorld: any VehicleWorldPort {
        fakeVehicleWorld
    }

    var storyManager: any StoryManagerPort {
        fakeStoryManager
    }

    var storyWorld: any StoryWorldPort {
        fakeStoryWorld
    }

    var streamer: any CellStreamerPort {
        fakeStreamer
    }

    var furniture: any FurniturePort {
        fakeFurniture
    }

    var actorGraphWorld: any ActorGraphWorldPort {
        fakeActorGraphWorld
    }

    var menuWorld: any MenuWorldPort {
        fakeMenuWorld
    }

    var subtitles: any SubtitlePort {
        fakeSubtitles
    }

    var worldState: any WorldStateStorePort {
        fakeWorldState
    }

    func animatedPose(for key: ReferenceKey) -> [String: float4x4]? {
        poses[key]
    }
}
