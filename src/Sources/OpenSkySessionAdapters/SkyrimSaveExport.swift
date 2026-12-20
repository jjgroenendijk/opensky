// Writes the session as a Skyrim `.ess` in the saves folder setting. Each export gets a
// new file name, so a save the game wrote is never replaced. The mapping lives in
// `ESSExporter`. See docs/opensky/saves/ess-export.md.

public import Foundation
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMenusInterface
import OpenSkyProgressionInterface
import OpenSkyRuntimeState
public import OpenSkySave
public import OpenSkySaveInterface
public import OpenSkySessionInterface
import OpenSkyWorldState

nonisolated public enum SkyrimSaveExportError: Error, LocalizedError {
    case noSavesFolder

    public var errorDescription: String? {
        switch self {
        case .noSavesFolder: "No Skyrim saves folder is set."
        }
    }
}

/// What `SkyrimSaveExport` reads from the session. `GameViewController` conforms.
@MainActor
public protocol SkyrimSaveExportHost: AnyObject, SendableMetatype {
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var progression: any ProgressionPort { get }
    var runtimeState: any RuntimeStatePort { get }
    /// The wall time an export stamps into the save.
    var exportDate: Date { get }
}

@MainActor
public enum SkyrimSaveExport {
    /// Reads the plugins off the main actor, then encodes and writes the file.
    public static func export(
        _ contents: OpenSkySaveContents, game: any SkyrimSaveExportHost
    ) async throws -> (url: URL, report: ESSExportReport) {
        guard let directory = ESSSaveFolderSetting.folder() else {
            throw SkyrimSaveExportError.noSavesFolder
        }
        let folder = ESSSaveFolder(directory: directory)
        let root = try GameDataLocator.locate()
        let index = await ESSPluginIndex.load(forExport: contents, root: root)
        let records = ESSPluginRecords(
            index: index, baselines: game.inventory.runtime?.inventory.baselines
        )
        let header = ESSExportHeader(
            saveNumber: UInt32(attempt { try folder.saveURLs().count } ?? 0) + 1,
            gameDate: gameDate(contents.clock ?? GameClock(), game: game),
            experienceForNextLevel: game.progression.leveling?.experienceForNextLevel ?? 0,
            savedAt: game.exportDate
        )
        let result = try ESSExporter.run(contents, records: records, header: header)
        let url = try await folder.writeExport(result.data)
        game.hud.showNotification("Exported \(url.lastPathComponent): \(result.report.summary)")
        return (url, result.report)
    }

    /// The date line the game's own menus show, which the load list prints.
    private static func gameDate(_ clock: GameClock, game: any SkyrimSaveExportHost) -> String {
        game.runtimeState.dateLine(of: clock)
    }
}
