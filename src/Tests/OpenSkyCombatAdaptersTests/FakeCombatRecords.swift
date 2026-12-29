// Record stores for the combat adapters: every store empty unless a test sets it.

import Foundation
import OpenSkyAudio
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface

final class FakeCombatRecords: CombatRecordsPort {
    var factionStore: FactionStore?
    var formListStore: FormListStore?
    var gameSettings = GameSettingStore(plugins: [])
    var magicItemPluginName: String?
    var locationKeywords: KeywordStore?
    var locationStore: LocationStore?
    var magicEffectStore: MagicEffectStore?
    var questStore: QuestStore?
    var leveledScriptEdits: LeveledScriptEdits?
    var scriptFileSystem: (any GameFileSource)?
    var footstepStore: FootstepStore?
    var materialTypes: MaterialTypeIndex?
    var soundStore: SoundRecordStore?
    var actorValueBaselines: ActorValueBaselineResolver?
    var speechCheckSettings = SpeechCheckSettings.fallback
    var miscStatSources = MiscStatSources()
    var presentationRecords: PresentationRecordStore?
    var inventoryBaselines: InventoryBaselineResolver?
    var effectRecords: EffectRecordStore?
    var combatSettings = CombatSettings.synthetic
    var archerySettings = ArcherySettings.synthetic
    var difficultySettings = DifficultySettings.synthetic
    var encounterZones: EncounterZoneStore?

    /// One race record with `flags` at DATA 0x20, and `NAM7` when it has a decapitation
    /// effect.
    static func race(
        formID: UInt32, flags: Race.Flags, decapitationEffect: UInt32? = nil
    ) throws -> Race {
        var data = Data(count: 0x20)
        data.appendUInt32(flags.rawValue)
        data.append(Data(count: 128 - data.count))
        let effect = decapitationEffect.map {
            ESMFixture.field("NAM7", ESMFixture.u32($0))
        } ?? Data()
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record(
                "RACE", formID: formID, data: ESMFixture.field("DATA", data) + effect
            )
        ])
        return try Race(record: ESMFixture.firstRecord(type: "RACE", in: file), localized: false)
    }

    /// Baselines whose only record is `race`, read from `pluginName`.
    static func baselines(race: Race, pluginName: String) -> ActorValueBaselineResolver {
        ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(actors: [:], leveledActors: [:]),
            races: [race.formID.rawValue: race],
            pluginName: pluginName
        ))
    }
}
