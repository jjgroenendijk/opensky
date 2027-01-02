// The scope reaches its ports and factories through these protocols, so it does not
// name the types that read it back (design rule 4, docs/opensky/decisions/design-metrics.md).

import Foundation
import MetalKit
import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyActors
import OpenSkyAgentAdapters
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCamera
import OpenSkyCells
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyCrime
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyEffects
import OpenSkyFactions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryAdapters
import OpenSkyInventoryInterface
import OpenSkyLoading
import OpenSkyMagic
import OpenSkyMagicAdapters
import OpenSkyMagicInterface
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyObjectAnimation
import OpenSkyPerception
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyProgression
import OpenSkyProgressionAdapters
import OpenSkyQuests
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptAdapters
import OpenSkyScripting
import OpenSkySessionAdapters
import OpenSkySessionInterface
import OpenSkyStoryAdapters
import OpenSkyWorld
import OpenSkyWorldState

/// Every adapter host the session ports answer, so each adapter sees only its part.
protocol SessionPortSet:
    AIWorldHost, ActivationBodyFadeHost, ActivationFailedSoundHost, ActivationRefusalWorldHost,
    ActorGraphWorldHost, ActorBreathHost, ActorGamepadHost, ActorNamesHost, EnabledActorsHost,
    ActorDressHost, ActorStanceHost,
    ActorWorldHost,
    AgentWorldHost,
    AnimationEventWorldHost, AudioWorldHost, BeastFormWorldHost, BenchmarkWorldHost,
    CinematicCameraWorldHost, CombatWorldHost, ContainerMenuHost, CrimeWorldHost,
    DialogueCameraHost, DialogueMenuHost, DialogueWorldHost, DragonFlightWorldHost,
    ActorCameraBodiesHost, ClothWorldHost, EffectGraphWorldHost, EffectsWorldHost,
    FollowerCommandWorldHost, IdleWorldHost,
    InventoryMenuHost, InventoryWorldHost, JournalMenuHost, JournalAliasHost,
    LoadingScreenWorldHost, LockWorldHost, CompassHost,
    LockpickingMenuHost, MagicWorldHost, MapWorldHost, MenuHotkeyHost,
    MenuTickHost, MenuPlayRoutesHost, MenuFrontRoutesHost, MenuScreensHost, MenuScreensWorldHost,
    MenuSoundHost, MenuWorldHost, MessageWorldHost, MountCandidateHost,
    MountDismountHost, MountTravelHost, MountWorldHost,
    MovieWorldHost, PlayerGrabHost,
    ObjectAnimationWorldHost, ObjectTrapContactHost, PerkActivationWorldHost, PlayerWorldHost,
    ProgressionWorldHost,
    RagdollWorldHost, RuntimeStateWorldHost, SaveGameWorldHost, SaveRefusalHost,
    ScriptWorldHost,
    SkyrimSaveExportHost, SkyrimSaveImportHost, StoryWorldHost, StoryVoiceFilesHost,
    VehicleWorldHost,
    VehicleSeatedLookHost, PlayerFeedingHost, RiderDismountHost,
    SystemMenuWorld,
    AgentRenderHost, AgentActorsHost, AgentMotionHost, AgentDestructionHost, AgentBehaviourHost,
    AgentObjectsHost,
    AgentSocialHost,
    AgentMenuReadoutHost, AgentScreensHost, AgentEventsHost, AgentPlayerReadoutHost,
    AgentGameplayReadoutHost, ActorGraphVoiceHost, CombatPainHost, MagicVoiceLinesHost,
    AIPackageShoutHost,
    AgentFrameReadoutHost, AgentActorReadoutHost, AgentTargetPlaceHost, AgentItemsHost,
    AgentViewHost, AgentInputHost,
    AgentCaptureHost, AgentChangesHost, ScriptActorBindingsHost, ScriptPerkBindingsHost,
    ScriptActorResetHost,
    ScriptSessionBindingsHost, ScriptBodyFadeHost,
    ScriptPlayerBindingsHost, ScriptReferenceBindingsHost, ScriptSoundBindingsHost,
    ScriptPhysicsBindingsHost, ScriptNodeBindingsHost, ScriptSkyBindingsHost,
    ScriptFeatureBindingsHost, AISeatingHost, AIDetectionSenseHost, AIPerceptionSenseHost,
    AIGuardHost, AIPackageFindHost, AIPackageFoodHost, AIPackageGreetHost,
    AIPackageWeaponHost,
    AINavigationHost, AIPackageMovesHost, AIPackageStateHost, AIPackageActsHost,
    AIPackageSituationsHost, AIBodyPointsHost, AIBumpsHost,
    OwnerDoorLocksHost,
    CombatSpellCastsHost, CombatImpactEffectsHost, CombatReportsHost, CombatActorFactsHost,
    CombatGearHost, CombatPickupHost, CombatGroupsHost, CombatWitnessHost, CombatMotionHost,
    CombatBodySpeedsHost,
    CombatOutcomesHost, CombatSearchHost, CombatFlightHost, CombatPeaceHost,
    MagicArchetypeEffectsHost,
    MagicCastSoundsHost,
    MagicSpellDeliveryHost, MagicHeldMagicHost, MagicSummonedActorsHost, MagicWorldFactsHost,
    MagicDisarmHost, MagicSummonShowHost, MagicHeldBodiesHost,
    EffectsBodyImpulsesHost, EffectsDestructionHost, EffectsLocatorHost, EffectsTrapBlameHost,
    EffectsTrapControlHost, EffectsTrapWeaponHost, EffectsHazardLooksHost, EffectsHeldLightsHost,
    EffectsBlastsHost,
    EffectsEffectPlacementHost,
    RagdollRecoveryHost, RagdollRemainsHost, RagdollPlayerFallHost, RagdollPoseReadsHost,
    RagdollDeathsHost, HeldDeathsHost, KillCountHost, RuntimeStateSessionClockHost,
    RuntimeStateConditionReadsHost,
    RuntimeStateRunningStateHost, RuntimeStateSaveContentsHost, RuntimeStateSessionLoadHost,
    RuntimeStateActorResetHost,
    RuntimeStateLiveSeamsHost, RuntimeStateSurroundingsHost, RuntimeStateGamePackagesHost,
    RuntimeStateReferenceMotionHost, RuntimeStateInventoryFactsHost, StoryAmbientTalkHost,
    StoryPlayerActsHost, StoryCommentWitnessHost,
    StoryScriptedSayHost, StorySocialActsHost, StorySocialSearchHost, StorySceneLinesHost,
    StorySceneCastHost, StorySceneFacingHost,
    StoryPlayerDetectionHost, StoryConversationPairHost,
    MenuWorldActorResetHost, MenuWorldSettingsApplyHost,
    MenuWorldSkillsRaceHost, MenuWorldRaceGearHost, MenuWorldNewGameHost, MenuWorldScriptMenusHost,
    MenuWorldTeleportsHost, MenuScreensCraftingDeskHost, MenuScreensGuidesHost, MenuScreensRestHost,
    MenuScreensGiftListsHost, ItemMenuBarHost, DragonFlightCandidatesHost,
    DragonGrabBodiesHost,
    LoadingScreenPresentationHost,
    ActorGraphGraphEventsHost, BenchmarkTourSettingsHost, DialogueMenuSpeechHost,
    LockpickingBoardHost, MountDragonRidingHost, MessageCameraEffectsHost,
    FollowerCommandTasksHost, IdlePlacementHost, PlayerFirstPersonHost, PlayerFaceHost,
    PlayerLooksHost, HeadLookFactsHost, PlayerBodyTurnHost,
    AudioListenerHost, AudioMixHost, CrimeFactionsHost, CrimeJailHost, CrimeActorsHost,
    ProgressionTrainingHost, ProgressionEffectsHost, MapRecordsHost, MapTravelHost, MapQuestsHost,
    MapTravelContextHost,
    DialogueAimHost, DialogueBodiesHost, DialogueCameraFocusHost, DialogueSpeakersHost,
    DialogueOutcomesHost, InventoryDropsHost, InventoryReadoutsHost,
    InventoryPickpocketHost, InventoryPerksHost, InventoryRecipesHost, InventoryVendorHost,
    InventoryCommandsHost, MiscStatsDaysHost, MagicHazardHost {}

/// The parts of the session scope that take more than one line to build.
protocol GameSessionParts {
    func makePorts() -> any SessionPortSet
    func build(over stage: SessionStage)
    func makeSystemMenu() -> SystemMenuCoordinator
    func makeSaveGames() -> SaveGameWorldAdapter
    func makeRaceMenu() -> RaceMenuCoordinator
    func makeMenuScreenCoordinators() -> MenuScreenCoordinators
    func makeItemPreview(_ style: ItemPreviewStyle) -> ItemPreviewControls
    func makeContainerMenu() -> ContainerMenuController
    func makeSequenceDoors() -> SequenceDoorCoordinator
    func makeNodeControllers() -> NodeControllerCoordinator
    func makeMenuWorld() -> MenuWorldAdapter
    func makeAgentWorld() -> AgentWorldAdapter
    func makeBenchmarkWorld() -> BenchmarkWorldAdapter
    func makeScriptWorld() -> ScriptWorldAdapter
    func makePlayerWorld() -> PlayerWorldAdapter
    func makeNPCAnimation() -> NPCAnimationCoordinator
    func makeIdles() -> IdleCoordinator
    func makeObjectAnimationWorld() -> ObjectAnimationWorldAdapter
    func makeEffectModelPoser() -> EffectModelPoser
    func makeActorGraphs() -> ActorGraphCoordinator
    func makeScenes() -> SceneCoordinator
    func makeStoryManager() -> StoryManagerCoordinator
    func makeEffectsWorld() -> EffectsWorldAdapter
    func makeHazardWorld() -> HazardWorldAdapter
    func makeTrapControl() -> TrapControlAdapter
    func makeFactionWorld() -> FactionWorldAdapter
    func makeScripts() -> ScriptCoordinator
    func makeInventory() -> InventoryCoordinator
    func makeMagic() -> MagicCoordinator
    func makeEffects() -> EffectsCoordinator
    func makeCombat() -> CombatCoordinator
    func makeFurniture() -> FurnitureCoordinator
    func makeMounts() -> MountCoordinator
    func makeLoadingWorld() -> LoadingScreenWorldAdapter
}
