// One host for every AI adapter part, each port a generated fake.

import OpenSkyActorPresentation
import OpenSkyAIAdapters
import OpenSkyEngineTesting
import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkySessionTesting
import simd

@MainActor
final class AIHost: AIBodyPointsHost, AIBumpsHost, AIDetectionSenseHost, AIGuardHost,
    AIPackageFindHost,
    AIPackageFoodHost, AIPackageGreetHost, AIPackageWeaponHost,
    AINavigationHost,
    AIPackageActsHost,
    AIPackageShoutHost, AIPackageSituationsHost,
    AIPackageMovesHost, AIPackageStateHost, AIPerceptionSenseHost, AISeatingHost, AIWorldHost,
    FollowerCommandTasksHost, FollowerCommandWorldHost, OwnerDoorLocksHost
{
    let fakeActorGraphWorld = FakeActorGraphWorldPort()
    let fakeActorValues = FakeActorValuePort()
    let fakeActorWorld = FakeActorWorldPort()
    let fakeAiWorld = FakeAIWorldPort()
    let fakeCombat = FakeCombatPort()
    let fakeCrime = FakeCrimePort()
    let fakeCrimeWorld = FakeCrimeWorldPort()
    let fakeDialogue = FakeDialoguePort()
    let fakeDialogueMenu = FakeDialogueMenuPort()
    let fakeDragonFlightWorld = FakeDragonFlightWorldPort()
    let fakeEffectsWorld = FakeEffectsWorldPort()
    let fakeAudio = FakeAudioPort()
    let fakeFactions = FakeFactionPort()
    let fakeFollowerCommands = FakeFollowerCommandPort()
    let fakeFurniture = FakeFurniturePort()
    let fakeHeadTracking = FakeHeadTrackingPort()
    let fakeRagdoll = FakeRagdollPort()
    let fakeLoadingScreens = FakeLoadingScreenPort()
    let fakeIdleWorld = FakeIdleWorldPort()
    let fakeInventory = FakeInventoryPort()
    let fakeInventoryWorld = FakeInventoryWorldPort()
    let fakeMagic = FakeMagicPort()
    let fakeMenuScreens = FakeMenuScreensPort()
    let fakeMagicWorld = FakeMagicWorldPort()
    let fakeNpcAnimation = FakeNPCAnimationPort()
    let fakePackages = FakePackagePort()
    let fakePerception = FakePerceptionPort()
    let fakePerks = FakePerkPort()
    let fakeProgression = FakeProgressionPort()
    let fakeRuntimeState = FakeRuntimeStatePort()
    let fakeRuntimeStateWorld = FakeRuntimeStateWorldPort()
    let fakeScripts = FakeScriptPort()
    let fakeStoryWorld = FakeStoryWorldPort()
    let fakeStreamer = FakeCellStreamerPort()
    let fakeVehicleWorld = FakeVehicleWorldPort()
    let fakeMountWorld = FakeMountWorldPort()
    let fakeWorldState = {
        let store = FakeWorldStateStorePort()
        store.leveledRollResult = LeveledRoll(seed: 1, playerLevel: 1, encounterLevel: 1)
        return store
    }()

    var animationClips: ActorClipLoader?
    /// A session whose test sets no gait, speeds, or capsule gets a walking player.
    var gameSession: (any GameSessionPort)? {
        didSet {
            guard let session = gameSession as? FakeGameSessionPort else { return }
            let (locomotion, walk) = (session.locomotion, session.walkController)
            walk.capsuleValue = walk.capsuleValue ?? NamedBodies.standingCapsule
            locomotion.status.gaitValue = locomotion.status.gaitValue ?? NamedGait.gait("walk")
            locomotion.walkRunSpeedsValue = locomotion.walkRunSpeedsValue ?? (walk: 80, run: 370)
        }
    }

    var renderer: (any RendererPort)?
    var aiRecords: (any AIRecordsPort)?
    var poses: [ReferenceKey: [String: float4x4]] = [:]

    func animatedPose(for key: ReferenceKey) -> [String: float4x4]? {
        poses[key]
    }

    var menuScreens: any MenuScreensPort {
        fakeMenuScreens
    }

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

    var combat: any CombatPort {
        fakeCombat
    }

    var crime: any CrimePort {
        fakeCrime
    }

    var crimeWorld: any CrimeWorldPort {
        fakeCrimeWorld
    }

    var dialogue: any DialoguePort {
        fakeDialogue
    }

    var dialogueMenu: any DialogueMenuPort {
        fakeDialogueMenu
    }

    var dragonFlightWorld: any DragonFlightWorldPort {
        fakeDragonFlightWorld
    }

    var audio: any AudioPort {
        fakeAudio
    }

    var effectsWorld: any EffectsWorldPort {
        fakeEffectsWorld
    }

    var factions: any FactionPort {
        fakeFactions
    }

    var followerCommands: any FollowerCommandPort {
        fakeFollowerCommands
    }

    var furniture: any FurniturePort {
        fakeFurniture
    }

    var headTracking: any HeadTrackingPort {
        fakeHeadTracking
    }

    var ragdoll: any RagdollPort {
        fakeRagdoll
    }

    var loadingScreens: any LoadingScreenPort {
        fakeLoadingScreens
    }

    var idleWorld: any IdleWorldPort {
        fakeIdleWorld
    }

    var mountWorld: any MountWorldPort {
        fakeMountWorld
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

    var npcAnimation: any NPCAnimationPort {
        fakeNpcAnimation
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

    var progression: any ProgressionPort {
        fakeProgression
    }

    var runtimeState: any RuntimeStatePort {
        fakeRuntimeState
    }

    var runtimeStateWorld: any RuntimeStateWorldPort {
        fakeRuntimeStateWorld
    }

    var scripts: any ScriptPort {
        fakeScripts
    }

    var storyWorld: any StoryWorldPort {
        fakeStoryWorld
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
}
