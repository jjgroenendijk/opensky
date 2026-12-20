import OpenSkyCells
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkySessionInterface
import OpenSkyWorldInterface

/// What `MapRecordsAdapter` reads from the session.
@MainActor
public protocol MapRecordsHost: AnyObject, SendableMetatype {
    var streamer: any CellStreamerPort { get }
    var menuRecords: (any MenuRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `MapWorldAdapter` that reads the map's records.
public struct MapRecordsAdapter {
    let game: any MapRecordsHost
}

extension MapRecordsAdapter {
    var records: MenuRecordData? {
        game.menuRecords?.menuRecords
    }

    /// The map setting's worldspace, used without a last exterior worldspace.
    static let defaultMapWorldspace = "Tamriel"

    /// The top parent of the worldspace the player stands in, or indoors of the one they
    /// last stood in outside (docs/skyrim/ui/world-map.md#world-map).
    public var mapWorldspace: Worldspace? {
        guard let records else { return nil }
        let streamer = game.streamer
        let exterior = streamer.isInterior
            ? game.worldState.component(LastExteriorPlace.self, for: .player)?.worldspace
            : streamer.worldspaceEditorID
        return records.worldMapWorldspace(for: exterior, fallback: Self.defaultMapWorldspace)
    }

    public var mapSettings: MenuMapSettings {
        records?.mapSettings ?? .vanilla
    }
}
