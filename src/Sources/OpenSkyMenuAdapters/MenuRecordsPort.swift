// The record stores the menu adapters read. A port, so a test host can pass them
// without the whole world data.

public import OpenSkyAudio
public import OpenSkyCells
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPlayer
public import OpenSkyRenderCore

/// The loaded records and tuning a menu adapter reads.
nonisolated public protocol MenuRecordsPort: WorldRecordsPort {
    var menuRecords: MenuRecordData? { get }
    var encounterZones: EncounterZoneStore? { get }
    var movementConfiguration: PlayerMovementConfiguration { get }
    var presentationRecords: PresentationRecordStore? { get }
    var scriptFileSystem: (any GameFileSource)? { get }
    /// The lockpick item, so a quest route knows which locked doors the player can pick.
    var lockpickItem: FormID? { get }
    /// The sound records, for the audio menu's category rows.
    var soundStore: SoundRecordStore? { get }
}

nonisolated extension WorldDataStores: MenuRecordsPort {
    public var encounterZones: EncounterZoneStore? {
        rules.encounterZoneStore
    }
}

nonisolated extension MenuRecordsPort {
    /// The image space the main menu and loading screen scenes draw through.
    public var loadScreenImageSpace: ImageSpaceParameters? {
        menuRecords?.loadScreenImageSpace.map(ImageSpaceParameters.init)
    }
}
