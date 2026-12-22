// The record stores the session adapters read. A port, so a test host can pass them
// without the whole world data.

public import OpenSkyCells
public import OpenSkyGameData
public import OpenSkyWorld
public import OpenSkyWorldState

/// The loaded records the audio, runtime-state, and save adapters read.
nonisolated public protocol SessionRecordsPort: WorldRecordsPort, AudioRecordsPort {
    var globalStore: GlobalStore? { get }
    /// The encounter zones, whose location counts before a cell's own.
    var encounterZones: EncounterZoneStore? { get }
    /// The weather and region records, for a place's region name.
    var weatherStore: WeatherStore? { get }
}

extension WorldDataStores: SessionRecordsPort {
    public var encounterZones: EncounterZoneStore? {
        rules.encounterZoneStore
    }
}
