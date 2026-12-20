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
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var swfMovies: any SWFMovieSourcePort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Holds the journal's page model and movie state for `game`.
final class JournalMenuController {
    static let identifier = MenuIdentifier.journalMenu

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "Journal"
    )

    unowned let game: any JournalMenuHost
    let runtimeState: any RuntimeStatePort
    private(set) var model = JournalMenuModel.empty
    private(set) var isOpen = false
    /// The date and level the bottom bar shows.
    weak var bottomBar: (any JournalBottomBarSource)?
    let movie: MenuMovieSession

    init(game: any JournalMenuHost, runtimeState: any RuntimeStatePort) {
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
        questRuntime.map(aliasNaming(runtime:))
    }

    func aliasNaming(runtime: any QuestRuntimePort) -> QuestAliasNaming {
        JournalAliasNamer(game: game, globals: runtimeState.globalResolution())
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
            if let quest = renderer.swfRuntime.flatMap(QuestJournalMovieBridge.selectedQuest) {
                model.select(quest: quest)
            }
        } catch {
            movie.record(error)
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
                SystemMenuMovieBridge.activate(runtime: runtime) { [weak self] in
                    self?.close()
                }
                QuestJournalMovieBridge.activate(runtime: runtime)
                SystemMenuMovieBridge.showPlayerInfo(from: self?.bottomBar, runtime: runtime)
                self?.registerMovieCalls(runtime: runtime)
                QuestJournalMovieBridge.startQuestsPage(runtime: runtime)
            }
        ))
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
    unowned let game: any JournalMenuHost
    let globals: GlobalResolution

    func aliasNaming(runtime: any QuestRuntimePort) -> QuestAliasNaming {
        let aliases = runtime.aliasResolution()
        let playerName = game.menuWorld.playerNameAndRace.name
        var naming = QuestAliasNaming(
            name: { [weak game] quest, aliasID in
                // Only the page build calls this, on the main actor beside the
                // streamer. The assert traps if a caller moves it off.
                MainActor.assumeIsolated {
                    if let game, let stored = Self.stored(aliasID, quest, game) {
                        return game.menuWorld.name(of: stored)
                    }
                    guard
                        let streamer = game?.streamer,
                        let key = aliases.reference(alias: aliasID, in: quest)
                    else {
                        return nil
                    }
                    guard
                        key != .player,
                        let entry = streamer.referenceEntry(key: key),
                        let name = streamer.interactionName(reference: entry.formID),
                        !name.isEmpty
                    else {
                        return key == .player ? playerName : nil
                    }
                    return name
                }
            },
            isFemale: { [weak game] quest, aliasID in
                MainActor.assumeIsolated {
                    guard let game, let base = Self.base(aliasID, quest, aliases, game)
                    else { return nil }
                    return game.menuWorld.sex(ofBase: base).map { $0 == 1 }
                }
            }
        )
        naming.shortName = { [weak game] quest, aliasID in
            MainActor.assumeIsolated {
                guard
                    let game,
                    let base = Self.base(aliasID, quest, aliases, game) else { return nil }
                return game.menuWorld.shortName(ofBase: base)
            }
        }
        naming.raceName = { [weak game] quest, aliasID in
            MainActor.assumeIsolated {
                guard
                    let game,
                    let base = Self.base(aliasID, quest, aliases, game) else { return nil }
                return game.menuWorld.raceName(ofBase: base)
            }
        }
        let player = game.menuWorld.playerIdentity
        naming.player = AliasFill(
            name: playerName, isFemale: player?.isFemale,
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
        naming.global = { [weak game, globals] quest, name in
            MainActor.assumeIsolated {
                guard
                    let runtime = game?.scripts.bridge?.questRuntime,
                    let global = globals.formID(editorID: name)
                else { return nil }
                return runtime.textGlobalValue(global, on: quest)
            }
        }
        naming.globalIsFloat = { [globals] name in
            globals.formID(editorID: name).flatMap { globals.value(for: $0)?.type } == .float
        }
    }

    /// The object a "stores text" alias stored, so the name does not need loaded cells.
    private static func stored(
        _ aliasID: UInt32, _ quest: FormID, _ game: any JournalMenuHost
    ) -> FormID? {
        game.scripts.bridge?.questRuntime?.storedAliasObject(alias: aliasID, in: quest)
    }

    /// The actor base that fills one alias; the player's own base for the player.
    private static func base(
        _ aliasID: UInt32, _ quest: FormID, _ aliases: QuestAliasResolution,
        _ game: any JournalMenuHost
    ) -> FormID? {
        if let stored = stored(aliasID, quest, game) {
            return stored
        }
        guard let key = aliases.reference(alias: aliasID, in: quest) else { return nil }
        return key == .player ? MenuRecordData.playerBase
            : game.streamer.referenceEntry(key: key)?.placedActor?.base
    }
}

extension JournalMenuController {
    func tick(now: Double) {
        guard isOpen else { return }
        movie.advance(now: now)
    }
}
