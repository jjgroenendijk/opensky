// Saving and loading for the system menu, the quick keys, and autosaves. Each
// save carries a summary and a small picture for the save list.

public import Foundation
import Metal
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMenusInterface
import OpenSkyProgressionInterface
public import OpenSkyRendering
import OpenSkyRenderResources
public import OpenSkySave
public import OpenSkySaveInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld

/// What `SaveGameWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol SaveGameWorldHost: AnyObject, SendableMetatype {
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var scripts: any ScriptPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var mapWorld: any MapWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var playerSettings: any PlayerSettingsPort { get }
    var progression: any ProgressionPort { get }
    var renderer: (any RendererPort)? { get }
    var runtimeStateWorld: any RuntimeStateWorldPort { get }
    var streamer: any CellStreamerPort { get }
    var sessionRecords: (any SessionRecordsPort)? { get }
}

@MainActor
public final class SaveGameWorldAdapter: SaveGameService {
    static let thumbnailSize = (width: 192, height: 108)

    private let game: any SaveGameWorldHost
    private let saveFiles: any SkyrimSaveExportHost & SkyrimSaveImportHost
    private let refusals: SaveRefusals
    private let autosaves = AutosavePolicy()
    /// When the last save of any kind was written, for Save on Pause.
    public private(set) var lastSaveDate: Date?
    private let now: () -> Date
    private var sessionStart: Date
    private var playSecondsBefore: Double = 0
    /// The newest listing, so menus and autosave dates need no disk read.
    private var listings: [OpenSkySaveSlotListing] = []
    public private(set) var saveRows: [SaveSlotRow] = []
    public private(set) var lastSkyrimExport = SkyrimExportOutcome.none
    private var hasListed = false
    /// An autosave found the disk full; autosaves stay off until the app restarts.
    private var autosavesDisabled = false
    private var runningAutosave: Task<Void, Never>?
    /// Runs after an autosave is written and after a save is deleted. The game then asks
    /// the open pause menu for its rows again.
    public var onSaveFilesChanged: () -> Void = {}

    public init(
        game: some SaveGameWorldHost & SkyrimSaveExportHost & SkyrimSaveImportHost
            & SaveRefusalHost,
        now: @escaping () -> Date
    ) {
        self.now = now
        sessionStart = now()
        self.game = game
        saveFiles = game
        refusals = SaveRefusals(game: game)
    }

    /// The OpenSky saves, without the Skyrim imports.
    private var ownRows: [SaveSlotRow] {
        saveRows.filter { !$0.isImport }
    }

    /// A listing failure reads as no saves: the list is a readout.
    @discardableResult
    public func refreshSaveRows() async -> [SaveSlotRow] {
        // Read before the file work, because the game can end during it.
        let texts = saveTexts
        listings = await attempt { try await game.runtimeStateWorld.saveListings() } ?? []
        saveRows = await listings.map { Self.row($0, texts: texts) }
            + SkyrimSaveImport.rows()
        hasListed = true
        return saveRows
    }

    /// The summary and picture are taken now, before the file work starts.
    public func saveGame(slot: String?) async throws -> String {
        try await saveGame(slot: slot, picture: nil)
    }

    /// `picture` is one taken earlier; without it the save takes its own.
    private func saveGame(slot: String?, picture: SaveThumbnail?) async throws -> String {
        let name = slot ?? Self.newSlotName(existing: Set(ownRows.map(\.slot)))
        lastSaveDate = now()
        do {
            try await game.runtimeStateWorld.saveSession(
                slot: name, summary: summary(), thumbnail: picture ?? thumbnail()
            )
        } catch {
            throw Self.failure(error)
        }
        await refreshSaveRows()
        return name
    }

    public var isSavingDisabled: Bool {
        refusals.forbidSaving
    }

    public var isLoadingDisabled: Bool {
        hasListed && saveRows.isEmpty || refusals.forbidLoading
    }

    /// The summary and picture are taken now, as for an OpenSky save.
    public func exportSkyrimSave() async throws -> String {
        let contents = game.runtimeStateWorld.sessionContents(
            summary: summary(), thumbnail: thumbnail()
        )
        lastSkyrimExport = .running
        do {
            let (url, report) = try await SkyrimSaveExport.export(contents, game: saveFiles)
            lastSkyrimExport = .exported(url.lastPathComponent, report.lines)
            await refreshSaveRows()
            return url.lastPathComponent
        } catch {
            lastSkyrimExport = .failed(error.localizedDescription)
            throw error
        }
    }

    public func loadGame(slot: String) async throws {
        try await loadGame(slot: slot, acceptingChangedContent: false)
    }

    /// Play time continues from the loaded save. A Skyrim save starts it from zero.
    public func loadGame(slot: String, acceptingChangedContent: Bool) async throws {
        do {
            try await load(slot: slot, checksLoadOrder: !acceptingChangedContent)
            game.effectsWorld.removeWeatherEffects()
        } catch {
            throw Self.failure(error)
        }
    }

    private func load(slot: String, checksLoadOrder: Bool) async throws {
        game.effectsWorld.resetHealthCues()
        if SkyrimSaveImport.isImport(slot) {
            try await SkyrimSaveImport.load(slot: slot, game: saveFiles)
            await refreshSaveRows()
            resetPlayTime()
            lastSaveDate = now()
            return
        }
        if !listings.contains(where: { $0.slot == slot }) {
            await refreshSaveRows()
        }
        let playSeconds = listings.first { $0.slot == slot }?.summary?.summary?.playSeconds
        try await game.runtimeStateWorld.loadSession(slot: slot, checksLoadOrder: checksLoadOrder)
        game.inventory.refillTorch()
        playSecondsBefore = playSeconds ?? 0
        sessionStart = now()
        lastSaveDate = now()
    }

    public func deleteSave(slot: String) async throws {
        guard !SkyrimSaveImport.isImport(slot) else { return }
        try await game.runtimeStateWorld.deleteSave(slot: slot)
        await refreshSaveRows()
        onSaveFilesChanged()
    }

    /// A new game counts play time from zero.
    public func resetPlayTime() {
        playSecondsBefore = 0
        sessionStart = now()
        lastSaveDate = nil
    }

    /// The key does nothing while the Load row would be disabled
    /// (docs/skyrim/ui/system-menu.md#which-rows-can-be-chosen).
    public func quickload() {
        guard !refusals.forbidLoading else { return }
        let notices = game.mapWorld.settingTexts(SaveNoticeText.self)
        Task {
            if !hasListed {
                await refreshSaveRows()
            }
            guard listings.contains(where: { $0.slot == AutosavePolicy.quicksaveSlot }) else {
                game.hud.showNotification(notices[.noSave])
                return
            }
            game.hud.showNotification(notices[.quickloading])
            do {
                try await loadGame(slot: AutosavePolicy.quicksaveSlot)
            } catch {
                Self.logger
                    .error("[ERROR] quickload: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Papyrus `RequestSave` and `RequestAutoSave`: a save the script asked for, written
    /// whatever the autosave settings say. False when no session is running.
    public func requestSave(autosave: Bool) -> Bool {
        Task {
            if !hasListed {
                await refreshSaveRows()
            }
            let dates = Dictionary(ownRows.map { ($0.slot, $0.savedAt) }) { first, _ in first }
            do {
                _ = try await saveGame(slot: autosave ? autosaves.nextSlot(saved: dates) : nil)
            } catch {
                Self.logger
                    .error("[ERROR] script save: \(String(describing: error), privacy: .public)")
            }
        }
        return true
    }

    /// Writes an autosave when the player's settings ask for one. A script's saving lock
    /// skips it without a word.
    public func autosave(_ trigger: AutosaveTrigger) {
        guard !autosavesDisabled, !isSavingDisabled else { return }
        let settings = game.playerSettings.store
        let due = trigger == .pause
            ? autosaves.shouldSaveOnPause(settings: settings, lastSave: lastSaveDate, now: now())
            : autosaves.isEnabled(trigger, settings: settings)
        guard due else { return }
        game.hud.showNotification(game.mapWorld.settingTexts(SaveNoticeText.self)[.autosaving])
        runningAutosave = Task { await writeAutosave() }
    }

    /// Saves before iOS stops the app. A save begun after the game stopped at `stoppedAt`
    /// holds the same moment, so it is only waited for. The picture is drawn before the
    /// first wait, because iOS allows no drawing once the app is in the background.
    public func saveBeforeSuspension(stoppedAt: Date) async {
        if let runningAutosave {
            await runningAutosave.value
            return
        }
        guard
            lastSaveDate.map({ $0 < stoppedAt }) ?? true, !autosavesDisabled,
            !isSavingDisabled else { return }
        let picture = thumbnail()
        await writeAutosave(picture: picture)
    }

    private func writeAutosave(picture: SaveThumbnail? = nil) async {
        defer { runningAutosave = nil }
        if !hasListed {
            await refreshSaveRows()
        }
        let dates = Dictionary(ownRows.map { ($0.slot, $0.savedAt) }) { first, _ in first }
        do {
            let slot = autosaves.nextSlot(saved: dates)
            _ = try await saveGame(slot: slot, picture: picture)
            onSaveFilesChanged()
        } catch SaveFailure.outOfDiskSpace {
            autosavesDisabled = true
            game.hud.showNotification(saveTexts.autosaveDisabled)
        } catch {
            Self.logger.error("[ERROR] autosave: \(String(describing: error), privacy: .public)")
        }
    }

    /// The game's kind of failure for a save or load error.
    public static func failure(_ error: any Error) -> any Error {
        switch error {
        case is SaveFailure: error
        case OpenSkySaveStoreError.slotNotFound: SaveFailure.noLongerAvailable
        case is OpenSkySaveError: SaveFailure.corrupt
        case let cocoa as CocoaError where cocoa.code == .fileWriteOutOfSpace:
            SaveFailure.outOfDiskSpace
        case let posix as POSIXError where posix.code == .ENOSPC:
            SaveFailure.outOfDiskSpace
        case let cocoa as CocoaError
            where cocoa.code == .fileReadNoSuchFile || cocoa.code == .fileNoSuchFile:
            SaveFailure.fileNotFound
        case let cocoa as CocoaError where cocoa.isFileError:
            SaveFailure.deviceError
        default: error
        }
    }

    public static func newSlotName(existing: Set<String>) -> String {
        var number = existing.count + 1
        while existing.contains("Save \(number)") {
            number += 1
        }
        return "Save \(number)"
    }

    private var snapshot: SaveSnapshot {
        SaveSnapshot(game: game)
    }

    private func summary() -> SaveSummary {
        snapshot.summary(playSeconds: playSecondsBefore + now().timeIntervalSince(sessionStart))
    }

    public func currentFramePicture() -> SaveSlotPicture? {
        thumbnail().map { SaveSlotPicture(width: $0.width, height: $0.height, rgba: $0.rgba) }
    }

    private func thumbnail() -> SaveThumbnail? {
        snapshot.thumbnail()
    }

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "Saves"
    )
}

extension SaveGameWorldAdapter: SaveGameWorldPort {}

extension SaveGameWorldAdapter {
    public var saveTexts: SaveTexts {
        snapshot.saveTexts
    }

    public static func row(
        _ listing: OpenSkySaveSlotListing, texts: SaveTexts = .vanilla
    ) -> SaveSlotRow {
        SaveSnapshot.row(listing, texts: texts)
    }
}

/// What a save records about the moment it is taken: the summary, the place, the picture,
/// and the menu row of a listed save.
struct SaveSnapshot {
    let game: any SaveGameWorldHost

    var saveTexts: SaveTexts {
        game.sessionRecords.map {
            SaveTexts.resolve(store: $0.gameSettings) { [game] in game.mapWorld.text($0) }
        } ?? .vanilla
    }

    func summary(playSeconds: Double) -> SaveSummary {
        let identity = game.menuWorld.playerNameAndRace
        return SaveSummary(
            characterName: identity.name, level: game.progression.leveling?.level ?? 1,
            raceName: identity.race, locationName: locationName(),
            playSeconds: playSeconds
        )
    }

    /// The player's place by name, as the game's save list shows it: the map name of the
    /// cell's regions, else the cell's name, else the world's.
    func locationName() -> String {
        let texts = saveTexts
        guard game.streamer.currentCellLocation != nil else { return texts.unknownLocation }
        let names = game.streamer.playerCellNames
        let text = { [game] (value: LString) in game.mapWorld.text(value) }
        let regions = game.sessionRecords?.weatherStore?.mapCandidates(
            game.streamer.playerRegions, text: text
        ) ?? []
        return RegionPlaceName.name(
            of: .loadedCell(regions: regions, name: names.cell.flatMap(text)),
            worldName: names.world.flatMap(text), wilderness: texts.wilderness
        )
    }

    func thumbnail() -> SaveThumbnail? {
        guard
            let texture = attempt({ try game.renderer?.renderOffscreen(
                width: SaveGameWorldAdapter.thumbnailSize.width,
                height: SaveGameWorldAdapter.thumbnailSize.height
            ) })
        else { return nil }
        return SaveThumbnail(
            width: texture.width, height: texture.height,
            rgba: FrameScreenshot.rgbaBytes(from: texture)
        )
    }

    static func row(
        _ listing: OpenSkySaveSlotListing, texts: SaveTexts = .vanilla
    ) -> SaveSlotRow {
        let summary = listing.summary?.summary
        let savedAt = listing.summary.map {
            Date(timeIntervalSince1970: TimeInterval($0.metadata.creationTimestamp))
        } ?? listing.modified
        let title = summary.map {
            texts.title(slot: listing.slot, characterName: $0.characterName)
        } ?? listing.slot
        let detail = summary.map {
            texts.detail(
                level: Int($0.level), location: $0.locationName,
                playTime: SavePlayTime.text(seconds: $0.playSeconds)
            )
        } ?? listing.error ?? ""
        let thumbnail = listing.summary?.thumbnail
        return SaveSlotRow(
            slot: listing.slot, title: title, detail: detail, savedAt: savedAt,
            hasThumbnail: thumbnail != nil, error: listing.error,
            character: summary.map {
                SaveSlotCharacter(
                    name: $0.characterName, race: $0.raceName, level: $0.level,
                    playTime: SavePlayTime.text(seconds: $0.playSeconds)
                )
            },
            picture: thumbnail.map {
                SaveSlotPicture(width: $0.width, height: $0.height, rgba: $0.rgba)
            }
        )
    }
}
