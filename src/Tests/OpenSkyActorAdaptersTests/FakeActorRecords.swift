// Record stores for the actor adapters: every store empty unless a test sets it.

import OpenSkyActorAdapters
import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyWorldInterface

final class FakeActorRecords: ActorRecordsPort {
    var factionStore: FactionStore?
    var formListStore: FormListStore?
    var worldspaceIDs: [String: ResolvedFormID] = [:]
    var dragonMountWorldspaces: ResolvedFormID?
    var gameSettings = GameSettingStore(plugins: [])
    var magicItemPluginName: String?
    var locationKeywords: KeywordStore?
    var locationStore: LocationStore?
    var magicEffectStore: MagicEffectStore?
    var questStore: QuestStore?
    var leveledScriptEdits: LeveledScriptEdits?
    var actorValueBaselines: ActorValueBaselineResolver?
    var speechCheckSettings = SpeechCheckSettings.fallback
    var miscStatSources = MiscStatSources()
    var presentationRecords: PresentationRecordStore?
    var dragonFlightSettings = DragonFlightSettings()
    var idleStore: IdleStore?
    var mountMovementConfiguration = PlayerMovementConfiguration.synthetic
    var movementTypes = MovementTypeStore.empty
    var packageStore: PackageStore?
    var rootBehaviors: [String: String] = [:]
    var scriptFileSystem: (any GameFileSource)?
    var materialTypes: MaterialTypeIndex?
}
