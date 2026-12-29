// One host for every Magic adapter part, each port a generated fake.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicAdapters
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkySessionTesting

@MainActor
final class MagicHost: MagicWorldHost, MagicArchetypeEffectsHost, MagicCastSoundsHost,
    MagicVoiceLinesHost,
    MagicSpellDeliveryHost,
    MagicHeldMagicHost, MagicHazardHost, MagicSummonedActorsHost, MagicWorldFactsHost,
    MagicDisarmHost, MagicSummonShowHost, MagicHeldBodiesHost
{
    let fakeActorGraphs = FakeActorGraphPort()
    let fakeActorValues = FakeActorValuePort()
    let fakeActorWorld = FakeActorWorldPort()
    let fakeAIWorld = FakeAIWorldPort()
    let fakeCombat = FakeCombatPort()
    let fakeDialogue = FakeDialoguePort()
    let fakeCombatWorld = FakeCombatWorldPort()
    let fakeControllerRumble = FakeControllerRumblePort()
    let fakeEffects = FakeEffectsPort()
    let fakeEffectsWorld = FakeEffectsWorldPort()
    let fakeFactions = FakeFactionPort()
    let fakeHazardWorld = FakeHazardWorldPort()
    let fakeHazards = FakeHazardPort()
    let fakeHUD = FakeHUDPort()
    let fakeIdleWorld = FakeIdleWorldPort()
    let fakeInventory = FakeInventoryPort()
    let fakeInventoryWorld = FakeInventoryWorldPort()
    let fakeMagic = FakeMagicPort()
    let fakeMapWorld = FakeMapWorldPort()
    let fakeMenuWorld = FakeMenuWorldPort()
    let fakeMessages = FakeMessageCoordinatorPort()
    let fakeMountWorld = FakeMountWorldPort()
    let fakePackages = FakePackagePort()
    let fakePerks = FakePerkPort()
    let fakePlayerGrab = FakePlayerGrabPort()
    let fakeProgression = FakeProgressionPort()
    let fakeRagdoll = FakeRagdollPort()
    let fakeRuntimeState = FakeRuntimeStatePort()
    let fakeScripts = FakeScriptPort()
    let fakeStoryWorld = FakeStoryWorldPort()
    let fakeStreamer = FakeCellStreamerPort()
    let fakeWorldState = FakeWorldStateStorePort()
    var worldRecords: (any WorldRecordsPort)?
    var renderer: (any RendererPort)?

    init() {
        fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
    }

    var ragdoll: any RagdollPort {
        fakeRagdoll
    }

    var idleWorld: any IdleWorldPort {
        fakeIdleWorld
    }

    var actorGraphs: any ActorGraphPort {
        fakeActorGraphs
    }

    var actorValues: any ActorValuePort {
        fakeActorValues
    }

    var aiWorld: any AIWorldPort {
        fakeAIWorld
    }

    var actorWorld: any ActorWorldPort {
        fakeActorWorld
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

    var effects: any EffectsPort {
        fakeEffects
    }

    var effectsWorld: any EffectsWorldPort {
        fakeEffectsWorld
    }

    var factions: any FactionPort {
        fakeFactions
    }

    var hazardWorld: any HazardWorldPort {
        fakeHazardWorld
    }

    var hazards: any HazardPort {
        fakeHazards
    }

    var hud: any HUDPort {
        fakeHUD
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

    var menuWorld: any MenuWorldPort {
        fakeMenuWorld
    }

    var messages: any MessageCoordinatorPort {
        fakeMessages
    }

    var playbacks: [ReferenceKey: any ActorAnimationPlaybackPort] = [:]

    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)? {
        playbacks[key]
    }

    var mountWorld: any MountWorldPort {
        fakeMountWorld
    }

    var packages: any PackagePort {
        fakePackages
    }

    var perks: any PerkPort {
        fakePerks
    }

    var playerGrab: any PlayerGrabPort {
        fakePlayerGrab
    }

    var progression: any ProgressionPort {
        fakeProgression
    }

    var runtimeState: any RuntimeStatePort {
        fakeRuntimeState
    }

    var scripts: any ScriptPort {
        fakeScripts
    }

    var dialogue: any DialoguePort {
        fakeDialogue
    }

    var storyWorld: any StoryWorldPort {
        fakeStoryWorld
    }

    var streamer: any CellStreamerPort {
        fakeStreamer
    }

    var worldState: any WorldStateStorePort {
        fakeWorldState
    }

    var fakeGameSession: FakeGameSessionPort?
    var gameSession: (any GameSessionPort)? {
        fakeGameSession
    }

    let fakePerception = FakePerceptionPort()
    var perception: any PerceptionPort {
        fakePerception
    }
}
