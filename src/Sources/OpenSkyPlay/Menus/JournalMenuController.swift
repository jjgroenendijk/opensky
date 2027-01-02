// The journal: the Quests page of `quest_journal.swf`, which asks for its rows
// from `JournalMenuModel`.
// The system menu is the same movie, so its bridge makes the lifecycle calls
// and carries the input, and the two cannot be open at once. Every quest
// change is a `JournalCoordinator` call. See docs/skyrim/ui/journal.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `JournalMenuController` reads from the session. `GameViewController` conforms.
@MainActor
protocol JournalMenuHost: MenuInputConsumer, Sendable, SendableMetatype {
    var hud: any HUDPort { get }
    var journal: any JournalPort { get }
    var localizedStringsLoader: (() -> LocalizedStrings)? { get }
    var mapMenu: any MapMenuPort { get }
    var mapWorld: any MapWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var menuMode: any MenuModePort { get }
    var renderer: (any RendererPort)? { get }
    var saveGames: any SaveGameWorldPort { get }
    var scripts: any ScriptPort { get }
    var swfMovies: any SWFMovieSourcePort { get }
    var worldState: any WorldStateStorePort { get }
}

/// What `JournalAliasNamer` reads from the session.
@MainActor
protocol JournalAliasHost: AnyObject, Sendable, SendableMetatype {
    var factions: any FactionPort { get }
    var mapWorld: any MapWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var messageWorld: any MessageWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Holds the journal's page model and movie state for `game`.
final class JournalMenuController {
    static let identifier = MenuIdentifier.journalMenu

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "Journal"
    )

    unowned let game: any JournalMenuHost & JournalAliasHost
    let runtimeState: any RuntimeStatePort
    private(set) var model = JournalMenuModel.empty
    private(set) var isOpen = false
    /// The date and level the bottom bar shows.
    weak var bottomBar: (any JournalBottomBarSource)?
    let movie: MenuMovieSession

    init(game: any JournalMenuHost & JournalAliasHost, runtimeState: any RuntimeStatePort) {
        self.game = game
        self.runtimeState = runtimeState
        movie = MenuMovieSession(
            movies: game.swfMovies, hud: game.hud, label: "journal movie", logger: Self.logger
        ) { [unowned game] in game.renderer }
    }

    var journal: any JournalPort {
        game.journal
    }

    // MARK: - Lifecycle

    func open() {
        guard !isOpen else { return }
        isOpen = true
        refreshModel()
        game.menuMode.inputConsumer = game
        game.menuMode.present(Self.identifier)
        startMovie()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        game.menuMode.dismiss(Self.identifier)
        movie.stop()
    }

    /// Keeps the current selection and list.
    private func refreshModel() {
        guard let runtime = journal.runtime else {
            model = .empty
            return
        }
        model = JournalMenuModel.build(
            runtime: runtime,
            strings: journal.strings,
            aliases: aliasNaming(runtime: runtime),
            olderAliases: { aliasNaming(runtime: runtime, olderRun: $0) },
            selectedIndex: max(model.selectedIndex, 0)
        )
        let wanted = journal.selectedEditorID.lowercased()
        let wantedID = runtime.quests.quest(editorID: journal.selectedEditorID)?.formID
        let row = model.entries.firstIndex { entry in
            entry.editorID.lowercased() == wanted
                || wantedID.map { entry.miscQuests.contains($0) } == true
        }
        guard !wanted.isEmpty, let row else { return }
        model.select(row)
    }

    /// Names an alias by its fill, but only while that reference is in a loaded
    /// cell. Otherwise the page shows the tag as written.
    /// The alias names of the running quests, once the quest runtime is up.
    var currentAliasNaming: QuestAliasNaming? {
        questRuntime.map { aliasNaming(runtime: $0) }
    }

    func aliasNaming(
        runtime: any QuestRuntimePort, olderRun: QuestJournalRun? = nil
    ) -> QuestAliasNaming {
        JournalAliasNamer(
            game: game, globals: runtimeState.globalResolution(), olderRun: olderRun
        )
        .aliasNaming(runtime: runtime)
    }

    // MARK: - Input

    /// The movie gets the event first and lays out the page itself. Its
    /// title-list selection is then read back into the model.
    func route(_ event: MenuInputEvent) {
        guard isOpen else { return }
        if case .button(.cancel) = event {
            close()
            return
        }
        guard let renderer = movie.loadedRenderer else {
            applyFallback(event)
            return
        }
        do {
            _ = try SystemMenuMovieBridge.send(event, renderer: renderer)
            if let row = renderer.swfRuntime.flatMap(QuestJournalMovieBridge.selectedRow) {
                model.select(row)
            }
        } catch {
            movie.record(error)
        }
    }

    /// The cursor goes to the movie, whose tabs and rows take clicks.
    func route(_ event: MenuPointerEvent) {
        guard isOpen else { return }
        guard let renderer = movie.loadedRenderer else {
            if event.phase == .pressed {
                route(.button(.accept))
            }
            return
        }
        movie.publish { TitleMenuMovieBridge.handle(event, runtime: $0) }
        if let row = renderer.swfRuntime.flatMap(QuestJournalMovieBridge.selectedRow) {
            model.select(row)
        }
    }

    /// Without a movie the readout's Up and Down still move the selection.
    private func applyFallback(_ event: MenuInputEvent) {
        switch event {
        case .move(.up): model.moveSelection(by: -1)
        case .move(.down): model.moveSelection(by: 1)
        default: break
        }
    }

    // MARK: - Movie

    /// The renderer owns one SWF layer; this takes it from the HUD. The fade is
    /// the one the system menu measured.
    private func startMovie() {
        movie.start(MenuMovie(
            path: QuestJournalMovieBridge.moviePath,
            activationTicks: SystemMenuMovieBridge.activationTicks,
            prepare: SystemMenuMovieBridge.prepare(runtime:),
            activate: { [weak self] runtime in
                SystemMenuMovieBridge.activate(runtime: runtime, rowStates: { [weak self] in
                    SystemMenuRowStates(
                        savingDisabled: self?.game.saveGames.isSavingDisabled ?? false,
                        loadingDisabled: self?.game.saveGames.isLoadingDisabled ?? false
                    )
                }, onClose: { [weak self] in
                    self?.close()
                })
                // The page asks for its rows as the tab opens, and only once.
                self?.registerMovieCalls(runtime: runtime)
                QuestJournalMovieBridge.activate(runtime: runtime)
                SystemMenuMovieBridge.showPlayerInfo(from: self?.bottomBar, runtime: runtime)
            }
        ))
    }

    /// The open page follows a change of the save files.
    func refreshRows() {
        guard let renderer = movie.loadedRenderer else { return }
        attempt { try renderer.updateSWFRuntime(SystemMenuMovieBridge.refreshRows(runtime:)) }
    }

    private func registerMovieCalls(runtime: SWFMovieRuntime) {
        QuestJournalMovieBridge.registerRequests(runtime: runtime) { [weak self] in
            self?.model ?? .empty
        }
        QuestJournalMovieBridge.registerCalls(
            runtime: runtime,
            toggleTracking: { [weak self] quest in
                let tracked = self?.journal.toggleTracking(quest)
                self?.refreshModel()
                return tracked
            },
            showMisc: { [weak self] shows in
                self?.journal.setShowsMiscObjectives(shows)
                self?.game.renderer?.swfSoundPlayer?(
                    shows ? QuestJournalMovieBridge.miscShownSound
                        : QuestJournalMovieBridge.miscHiddenSound
                )
                self?.refreshModel()
            },
            showOnMap: { [weak self] quest, objective in
                self?.close()
                self?.game.mapMenu.showQuestTarget(quest: quest, objective: objective)
            }
        )
        let stats = game.worldState.miscStats
        let rows = JournalStatRow.rows(stats, favorites: game.menuWorld.journalFavorites(stats))
        QuestJournalMovieBridge.publishStats(rows, runtime: runtime)
    }
}

extension JournalMenuController: JournalWorld {
    var questRuntime: QuestRuntime? {
        game.scripts.bridge?.questRuntime as? QuestRuntime
    }

    func loadStrings() -> LocalizedStrings? {
        game.localizedStringsLoader?()
    }
}

/// Names a quest alias by its fill, for the journal page. It holds the host, not the menu.
struct JournalAliasNamer {
    unowned let game: any JournalAliasHost
    let globals: GlobalResolution
    /// Its stored objects and globals stand in for those of the present run.
    let olderRun: QuestJournalRun?

    /// A tag reads only the object a "stores text" alias stored
    /// (docs/skyrim/ui/journal.md#alias-text).
    func aliasNaming(runtime: any QuestRuntimePort) -> QuestAliasNaming {
        // Only the page build calls these, on the main actor. The assert traps if a
        // caller moves them off.
        let stored = storedObject
        var naming = QuestAliasNaming(
            name: name(runtime: runtime, stored: stored),
            isFemale: { [weak game] quest, aliasID in
                MainActor.assumeIsolated {
                    guard let game, let base = stored(aliasID, quest) else { return nil }
                    return game.menuWorld.sex(ofBase: base).map { $0 == 1 }
                }
            }
        )
        naming.shortName = { [weak game] quest, aliasID in
            MainActor.assumeIsolated {
                guard let game, let base = stored(aliasID, quest) else { return nil }
                return game.menuWorld.shortName(ofBase: base)
            }
        }
        naming.raceName = { [weak game] quest, aliasID in
            MainActor.assumeIsolated {
                guard let game, let base = stored(aliasID, quest) else { return nil }
                return game.menuWorld.raceName(ofBase: base)
            }
        }
        naming.displayMessage = { [weak game] quest, message in
            MainActor.assumeIsolated {
                game?.messageWorld.displayMessage(message, of: quest)
            }
        }
        naming.relationshipWord = { [weak game] quest, first, second in
            MainActor.assumeIsolated {
                let base = { (alias: UInt32?) in
                    alias.map { stored($0, quest) } ?? MenuRecordData.playerBase
                }
                guard let game, let actor = base(first), let other = base(second)
                else { return nil }
                return Self.relationshipWord(of: actor, to: other, game)
            }
        }
        let player = game.menuWorld.playerIdentity
        naming.player = AliasFill(
            name: game.menuWorld.playerNameAndRace.name, isFemale: player?.isFemale,
            shortName: game.menuWorld.shortName(ofBase: MenuRecordData.playerBase),
            race: game.menuWorld.playerNameAndRace.race
        )
        naming.pronouns = game.mapWorld.settingTexts(PronounText.self)
        naming.replacementTexts = game.mapWorld.settingTexts(TextReplacementText.self)
        addGlobals(to: &naming)
        return naming
    }

    /// A `<Global=...>` tag reads the quest's own copy of a text global.
    private func addGlobals(to naming: inout QuestAliasNaming) {
        naming.global = { [weak game, globals, olderRun] quest, name in
            MainActor.assumeIsolated {
                guard let global = globals.formID(editorID: name) else { return nil }
                if let olderRun {
                    return olderRun.globals[global]
                }
                return game?.scripts.bridge?.questRuntime?.textGlobalValue(global, on: quest)
            }
        }
        naming.globalIsFloat = { [globals] name in
            globals.formID(editorID: name).flatMap { globals.value(for: $0)?.type } == .float
        }
    }

    /// The sex of the first one picks the word.
    private static func relationshipWord(
        of actor: FormID, to other: FormID, _ game: any JournalAliasHost
    ) -> String? {
        game.factions.associationWord(
            of: actor, to: other, female: game.menuWorld.sex(ofBase: actor) == 1
        )
    }

    /// The object a "stores text" alias of a quest stored, so the name does not need
    /// loaded cells.
    var storedObject: @MainActor @Sendable (UInt32, FormID) -> FormID? {
        { [weak game, olderRun] aliasID, quest in
            if let olderRun {
                return olderRun.objects[aliasID]
            }
            return game?.scripts.bridge?.questRuntime?.storedAliasObject(alias: aliasID, in: quest)
        }
    }

    /// The present run can also name a loaded reference that has no record name.
    private func name(
        runtime: any QuestRuntimePort,
        stored: @escaping @MainActor @Sendable (UInt32, FormID) -> FormID?
    ) -> @Sendable (FormID, UInt32) -> String? {
        let aliases = olderRun == nil ? runtime.aliasResolution() : nil
        return { [weak game] quest, aliasID in
            MainActor.assumeIsolated {
                guard let game, let base = stored(aliasID, quest) else { return nil }
                return game.menuWorld.name(of: base)
                    ?? Self.loadedName(aliases?.reference(alias: aliasID, in: quest), game)
            }
        }
    }

    /// The name of a loaded reference whose base no name lookup covers, such as a door.
    private static func loadedName(_ key: ReferenceKey?, _ game: any JournalAliasHost) -> String? {
        key.flatMap { game.streamer.referenceEntry(key: $0) }
            .flatMap { game.streamer.interactionName(reference: $0.formID) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }
}

extension JournalMenuController {
    func tick(now: Double) {
        guard isOpen else { return }
        movie.advance(now: now)
    }
}
