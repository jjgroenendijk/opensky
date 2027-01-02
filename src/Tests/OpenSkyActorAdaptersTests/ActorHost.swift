// One host for every Actor adapter part, each port a generated fake.

import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd

@MainActor
final class ActorHost: ActorCameraBodiesHost, ActorGraphGraphEventsHost, ActorGraphVoiceHost,
    ActorGraphWorldHost,
    ActorBreathHost,
    ActorDressHost, ActorGamepadHost, ActorNamesHost, ActorStanceHost,
    ActorWorldHost,
    AnimationEventWorldHost, ClothWorldHost, BeastFormWorldHost, DragonFlightCandidatesHost,
    DragonFlightWorldHost, DragonGrabBodiesHost,
    EffectGraphWorldHost, IdlePlacementHost, IdleWorldHost, MountCandidateHost,
    MountDismountHost, MountDragonRidingHost, MountTravelHost, MountWorldHost,
    ObjectAnimationWorldHost, ObjectTrapContactHost, PlayerFaceHost, PlayerFirstPersonHost,
    PlayerGrabHost, PlayerLooksHost, HeadLookFactsHost, PlayerBodyTurnHost,
    PlayerWorldHost, VehicleWorldHost, VehicleSeatedLookHost, PlayerFeedingHost,
    RiderDismountHost, EnabledActorsHost
{
    let fakeActorGraphWorld = FakeActorGraphWorldPort()
    let fakeRagdoll = FakeRagdollPort()
    let fakeActorGraphs = FakeActorGraphPort()
    let fakeActorValues = FakeActorValuePort()
    let fakeActorWorld = FakeActorWorldPort()
    let fakeMessageWorld = FakeMessageWorldPort()
    let fakeEffectsWorld = FakeEffectsWorldPort()
    let fakeAiWorld = FakeAIWorldPort()
    let fakeAudio = FakeAudioPort()
    let fakeCinematicCamera = FakeCinematicCameraPort()
    let fakeCombat = FakeCombatPort()
    let fakeCombatWorld = FakeCombatWorldPort()
    let fakeContainerMenu = FakeContainerMenuPort()
    let fakeCrime = FakeCrimePort()
    let fakeDialogueMenu = FakeDialogueMenuPort()
    let fakeDragonFlight: FakeDragonFlightPort = {
        let fake = FakeDragonFlightPort()
        fake.phaseResult = .grounded
        return fake
    }()

    let fakeEffectGraphs = FakeEffectGraphPort()
    let fakeEffects = FakeEffectsPort()
    let fakeFurniture = FakeFurniturePort()
    let fakeHeadTracking = FakeHeadTrackingPort()
    let fakeMenuRouter = FakeMenuRouterPort()
    let fakeHud = FakeHUDPort()
    let fakeIdleWorld = FakeIdleWorldPort.standing()
    let fakeIdles = FakeIdlePort.standing()
    let fakeInventory = FakeInventoryPort()
    let fakeInventoryWorld = FakeInventoryWorldPort()
    let fakeJournal = FakeJournalPort()
    let fakeLoadingScreens = FakeLoadingScreenPort()
    let fakeMagic = FakeMagicPort()
    let fakeMagicWorld = FakeMagicWorldPort()
    let fakeMapWorld = FakeMapWorldPort()
    let fakeMenuWorld = FakeMenuWorldPort()
    let fakeMessages = FakeMessageCoordinatorPort()
    let fakeMounts = FakeMountPort()
    let fakeMountWorld = FakeMountWorldPort()
    let fakeNpcAnimation = FakeNPCAnimationPort()
    let fakeNodeControllers = FakeNodeControllerPort()
    let fakeObjectAnimationWorld = FakeObjectAnimationWorldPort()
    let fakeObjectBehaviors = FakeObjectBehaviorPort()
    let fakePackages = FakePackagePort()
    let fakePerks = FakePerkPort()
    let fakePlayer = FakePlayerPort()
    let fakePlayerGrab: FakePlayerGrabPort = {
        let fake = FakePlayerGrabPort()
        fake.grabReadout = PlayerGrabReadout(isEnabled: true, phase: "idle")
        return fake
    }()

    let fakeRuntimeStateWorld = FakeRuntimeStateWorldPort()
    let fakeRuntimeState = FakeRuntimeStatePort()
    let fakeScripts = FakeScriptPort()
    let fakeSequenceDoors = FakeSequenceDoorPort()
    let fakeStreamer = FakeCellStreamerPort()
    let fakeStoryWorld = FakeStoryWorldPort()
    let fakeVehicleWorld = FakeVehicleWorldPort()
    let fakeVehicles = FakeVehiclePort()
    let fakePerception = FakePerceptionPort()
    let fakeScenes = FakeScenePort()
    let fakeStoryManager = FakeStoryManagerPort()
    let fakeWorldState = FakeWorldStateStorePort()
    var animationClips: ActorClipLoader?
    var audioFileSystem: (any GameFileSource)?
    var cellRunner: (any SerialCellBuildRunnerPort)?
    var gameSession: (any GameSessionPort)?
    var renderer: (any RendererPort)?
    var actorRecords: (any ActorRecordsPort)?
    var playbacks: [ReferenceKey: any ActorAnimationPlaybackPort] = [:]
    var poses: [ReferenceKey: [String: float4x4]] = [:]
    var itemWeights: [FormID: Float] = [:]
    private(set) var playerBodyCount = 0
    private(set) var firstPersonRigCount = 0

    var actorGraphWorld: any ActorGraphWorldPort {
        fakeActorGraphWorld
    }

    var npcAnimation: any NPCAnimationPort {
        fakeNpcAnimation
    }

    var actorGraphs: any ActorGraphPort {
        fakeActorGraphs
    }

    var actorValues: any ActorValuePort {
        fakeActorValues
    }

    var actorWorld: any ActorWorldPort {
        fakeActorWorld
    }

    var effectsWorld: any EffectsWorldPort {
        fakeEffectsWorld
    }

    var aiWorld: any AIWorldPort {
        fakeAiWorld
    }

    var audio: any AudioPort {
        fakeAudio
    }

    var storyWorld: any StoryWorldPort {
        fakeStoryWorld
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

    var containerMenu: any ContainerMenuPort {
        fakeContainerMenu
    }

    var crime: any CrimePort {
        fakeCrime
    }

    var dialogueMenu: any DialogueMenuPort {
        fakeDialogueMenu
    }

    var dragonFlight: any DragonFlightPort {
        fakeDragonFlight
    }

    var effectGraphs: any EffectGraphPort {
        fakeEffectGraphs
    }

    var effects: any EffectsPort {
        fakeEffects
    }

    var headTracking: any HeadTrackingPort {
        fakeHeadTracking
    }

    var menuRouter: any MenuRouterPort {
        fakeMenuRouter
    }

    var hud: any HUDPort {
        fakeHud
    }

    var furniture: any FurniturePort {
        fakeFurniture
    }

    var idleWorld: any IdleWorldPort {
        fakeIdleWorld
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

    var journal: any JournalPort {
        fakeJournal
    }

    var messageWorld: any MessageWorldPort {
        fakeMessageWorld
    }

    var magic: any MagicPort {
        fakeMagic
    }

    var magicWorld: any MagicWorldPort {
        fakeMagicWorld
    }

    var mapWorld: any MapWorldPort {
        fakeMapWorld
    }

    var menuWorld: any MenuWorldPort {
        fakeMenuWorld
    }

    var loadingScreens: any LoadingScreenPort {
        fakeLoadingScreens
    }

    var messages: any MessageCoordinatorPort {
        fakeMessages
    }

    var mounts: any MountPort {
        fakeMounts
    }

    var nodeControllers: any NodeControllerPort {
        fakeNodeControllers
    }

    var objectAnimationWorld: any ObjectAnimationWorldPort {
        fakeObjectAnimationWorld
    }

    var objectBehaviors: any ObjectBehaviorPort {
        fakeObjectBehaviors
    }

    var packages: any PackagePort {
        fakePackages
    }

    var perks: any PerkPort {
        fakePerks
    }

    var player: any PlayerPort {
        fakePlayer
    }

    var runtimeStateWorld: any RuntimeStateWorldPort {
        fakeRuntimeStateWorld
    }

    var runtimeState: any RuntimeStatePort {
        fakeRuntimeState
    }

    var scripts: any ScriptPort {
        fakeScripts
    }

    var sequenceDoors: any SequenceDoorPort {
        fakeSequenceDoors
    }

    var mountWorld: any MountWorldPort {
        fakeMountWorld
    }

    var playerGrab: any PlayerGrabPort {
        fakePlayerGrab
    }

    var ragdoll: any RagdollPort {
        fakeRagdoll
    }

    func itemWeight(of base: FormID) -> Float? {
        itemWeights[base]
    }

    var streamer: any CellStreamerPort {
        fakeStreamer
    }

    var vehicleWorld: any VehicleWorldPort {
        fakeVehicleWorld
    }

    var perception: any PerceptionPort {
        fakePerception
    }

    var scenes: any ScenePort {
        fakeScenes
    }

    var storyManager: any StoryManagerPort {
        fakeStoryManager
    }

    var vehicles: any VehiclePort {
        fakeVehicles
    }

    var worldState: any WorldStateStorePort {
        fakeWorldState
    }
}

extension ActorHost {
    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)? {
        playbacks[key]
    }

    func animatedPose(for key: ReferenceKey) -> [String: float4x4]? {
        poses[key]
    }

    func setPlayerBody(_: PlayerBody) throws {
        playerBodyCount += 1
    }

    func setPlayerFirstPersonRig(_: PlayerFirstPersonRig) throws {
        firstPersonRigCount += 1
    }
}
