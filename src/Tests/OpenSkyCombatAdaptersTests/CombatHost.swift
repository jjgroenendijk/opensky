// One host for every Combat adapter part, each port a generated fake.

import OpenSkyActorPresentation
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkySessionTesting
import simd

@MainActor
final class CombatHost: CinematicCameraWorldHost, CombatActorFactsHost, CombatBodySpeedsHost,
    CombatGearHost,
    CombatFlightHost, CombatPeaceHost, CombatImpactEffectsHost, CombatMotionHost,
    CombatOutcomesHost,
    CombatPainHost,
    CombatGroupsHost, CombatPickupHost, CombatReportsHost, CombatSearchHost, CombatWitnessHost,
    CombatSpellCastsHost, CombatWorldHost, EffectsBlastsHost, EffectsBodyImpulsesHost,
    EffectsDestructionHost,
    EffectsEffectPlacementHost, EffectsLocatorHost, EffectsTrapBlameHost,
    EffectsTrapControlHost, EffectsTrapWeaponHost, EffectsHazardLooksHost, EffectsHeldLightsHost,
    EffectsWorldHost,
    HeldDeathsHost, KillCountHost, RagdollDeathsHost, RagdollPlayerFallHost, RagdollPoseReadsHost,
    RagdollRecoveryHost,
    RagdollRemainsHost, RagdollWorldHost
{
    let fakeActorGraphWorld = FakeActorGraphWorldPort()
    let fakeActorGraphs = FakeActorGraphPort()
    let fakeActorValues = FakeActorValuePort()
    let fakeActorWorld = FakeActorWorldPort()
    let fakeAiWorld = FakeAIWorldPort()
    let fakeAudio = FakeAudioPort()
    let fakeCinematicCamera = FakeCinematicCameraPort()
    let fakeCinematicWorld = FakeCinematicCameraWorldPort()
    let fakeCombat = FakeCombatPort()
    let fakeCombatWorld = FakeCombatWorldPort()
    let fakeContainerMenu = FakeContainerMenuPort()
    let fakeControllerRumble = FakeControllerRumblePort()
    let fakeCrime = FakeCrimePort()
    let fakeDialogue = FakeDialoguePort()
    let fakeEffects = FakeEffectsPort()
    let fakeEffectsWorld = FakeEffectsWorldPort()
    let fakeFactions = FakeFactionPort()
    let fakeFurniture = FakeFurniturePort()
    let fakeHazardWorld = FakeHazardWorldPort()
    let fakeHazards = FakeHazardPort()
    let fakeHeadTracking = FakeHeadTrackingPort()
    let fakeHud = FakeHUDPort()
    let fakeIdleWorld = FakeIdleWorldPort.standing()
    let fakeDragonFlight = FakeDragonFlightPort()
    let fakeDragonFlightWorld = FakeDragonFlightWorldPort()
    let fakeInventory = FakeInventoryPort()
    let fakeInventoryWorld = FakeInventoryWorldPort()
    let fakeMagic = FakeMagicPort()
    let fakeMagicWorld = FakeMagicWorldPort()
    let fakeMapWorld = FakeMapWorldPort()
    let fakeMenuWorld = FakeMenuWorldPort()
    let fakeMessages = FakeMessageCoordinatorPort()
    let fakePackages = FakePackagePort()
    let fakePerception = FakePerceptionPort()
    let fakePerks = FakePerkPort()
    let fakePlayer = FakePlayerPort()
    let fakeProgression = FakeProgressionPort()
    let fakeRagdoll = FakeRagdollPort()
    let fakeRagdollWorld = FakeRagdollWorldPort()
    let fakeRuntimeState = FakeRuntimeStatePort()
    let fakeSaveGames = FakeSaveGameWorldPort()
    let fakeScripts = FakeScriptPort()
    let fakeStoryManager = FakeStoryManagerPort()
    let fakeStoryWorld = FakeStoryWorldPort()
    let fakeStreamer = FakeCellStreamerPort()
    let fakeObjectAnimationWorld = FakeObjectAnimationWorldPort()
    let fakeTitleMenu = FakeTitleMenuPort()
    let fakeVehicleWorld = FakeVehicleWorldPort()
    let fakeWorldState = FakeWorldStateStorePort()
    var combatRecords: (any CombatRecordsPort)?
    var powerAttackHoldDelay: Float = 0.3
    var renderer: (any RendererPort)?
    var gameSession: (any GameSessionPort)?
    let fakeMountWorld = FakeMountWorldPort()
    let fakeMounts = FakeMountPort()
    var mountWorld: any MountWorldPort {
        fakeMountWorld
    }

    var vehicleWorld: any VehicleWorldPort {
        fakeVehicleWorld
    }

    var audioFileSystem: (any GameFileSource)?
    var animationClips: ActorClipLoader?
    var animatedPoses: [ReferenceKey: [String: float4x4]] = [:]
    var playbacks: [ReferenceKey: any ActorAnimationPlaybackPort] = [:]
    var quitToMainMenuCalls = 0

    var actorGraphWorld: any ActorGraphWorldPort {
        fakeActorGraphWorld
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

    var aiWorld: any AIWorldPort {
        fakeAiWorld
    }

    var audio: any AudioPort {
        fakeAudio
    }

    var cinematicCamera: any CinematicCameraPort {
        fakeCinematicCamera
    }

    var cinematicWorld: any CinematicCameraWorldPort {
        fakeCinematicWorld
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

    var controllerRumble: any ControllerRumblePort {
        fakeControllerRumble
    }

    var crime: any CrimePort {
        fakeCrime
    }

    var dialogue: any DialoguePort {
        fakeDialogue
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

    var furniture: any FurniturePort {
        fakeFurniture
    }

    var hazardWorld: any HazardWorldPort {
        fakeHazardWorld
    }

    var hazards: any HazardPort {
        fakeHazards
    }

    var headTracking: any HeadTrackingPort {
        fakeHeadTracking
    }

    var hud: any HUDPort {
        fakeHud
    }

    var dragonFlight: any DragonFlightPort {
        fakeDragonFlight
    }

    var dragonFlightWorld: any DragonFlightWorldPort {
        fakeDragonFlightWorld
    }

    var idleWorld: any IdleWorldPort {
        fakeIdleWorld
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

    var magicWorld: any MagicWorldPort {
        fakeMagicWorld
    }

    var mapWorld: any MapWorldPort {
        fakeMapWorld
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

    var progression: any ProgressionPort {
        fakeProgression
    }

    var ragdoll: any RagdollPort {
        fakeRagdoll
    }

    var ragdollWorld: any RagdollWorldPort {
        fakeRagdollWorld
    }

    var runtimeState: any RuntimeStatePort {
        fakeRuntimeState
    }

    var saveGames: any SaveGameWorldPort {
        fakeSaveGames
    }

    var scripts: any ScriptPort {
        fakeScripts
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

    var objectAnimationWorld: any ObjectAnimationWorldPort {
        fakeObjectAnimationWorld
    }

    var titleMenu: any TitleMenuPort {
        fakeTitleMenu
    }

    var worldState: any WorldStateStorePort {
        fakeWorldState
    }

    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)? {
        playbacks[key]
    }

    func animatedPose(for key: ReferenceKey) -> [String: float4x4]? {
        animatedPoses[key]
    }

    func quitToMainMenu() {
        quitToMainMenuCalls += 1
    }
}
