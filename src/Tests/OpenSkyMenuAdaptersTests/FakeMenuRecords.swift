// Record stores for the Menu adapters: every store empty unless a test sets it.

import OpenSkyAudio
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyPlayer

final class FakeMenuRecords: MenuRecordsPort {
    var factionStore: FactionStore?
    var formListStore: FormListStore?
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
    var menuRecords: MenuRecordData?
    var encounterZones: EncounterZoneStore?
    var movementConfiguration = PlayerMovementConfiguration.synthetic
    var presentationRecords: PresentationRecordStore?
    var scriptFileSystem: (any GameFileSource)? = InMemoryFileSource()
    var lockpickItem: FormID?
    var soundStore: SoundRecordStore?
}
