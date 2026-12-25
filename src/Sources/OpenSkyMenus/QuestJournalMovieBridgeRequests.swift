// The two data requests of the journal's Quests page. The movie asks for the
// quest rows when the page starts and for a quest's objectives when it is
// highlighted, then lays out the page itself. See docs/skyrim/ui/journal.md.

import Foundation
import OpenSkyFormatsESM
public import OpenSkyFormatsSWF

nonisolated extension QuestJournalMovieBridge {
    public static let questsDataCall = "RequestQuestsData"
    public static let objectivesDataCall = "RequestObjectivesData"

    /// Answers both requests from `model`, read at the time of each call.
    public static func registerRequests(
        runtime: SWFMovieRuntime,
        model: @escaping @MainActor @Sendable () -> JournalMenuModel
    ) {
        runtime.registerHostFunction(questsDataCall) { call in
            guard case let .object(list) = call.arguments.first else {
                call.movie.runtime.noteMissing(questsDataCall)
                return nil
            }
            let model = MainActor.assumeIsolated { model() }
            MenuMovieEntryList.fill(list, with: questRows(model), runtime: call.movie)
            call.respond(questsDataAnswer(model))
            return nil
        }
        runtime.registerHostFunction(objectivesDataCall) { call in
            let model = MainActor.assumeIsolated { model() }
            fillObjectives(model, runtime: call.movie)
            return nil
        }
    }

    /// The rows `RequestQuestsData` fills in. The misc group is left out,
    /// because `onQuestsDataComplete` adds its own `$MISCELLANEOUS` row.
    public static func questRows(_ model: JournalMenuModel) -> [[String: AS2Value]] {
        model.entries.filter { !$0.isMiscGroup }.map { entry in
            var row = titleRow(entry)
            row["description"] = .string(entry.descriptionText)
            return row
        }
    }

    /// `onQuestsDataComplete(savedFormID, savedInstance, addMiscRow,
    /// miscRowActive, allowShowOnMap)`. The saved quest is the one the movie
    /// selects and scrolls to.
    public static func questsDataAnswer(_ model: JournalMenuModel) -> [AS2Value] {
        let misc = model.entries.first(where: \.isMiscGroup)
        let saved = model.selectedEntry?.id
        return [
            .number(saved.map { Double($0.quest.rawValue) } ?? -1),
            .number(saved.map { Double($0.run) } ?? -1), .boolean(misc != nil),
            .boolean(misc?.isTracked ?? false), .boolean(true)
        ]
    }

    /// Writes `objectives` onto the title list's selected row, which
    /// `onQuestHighlight` reads straight after the call.
    static func fillObjectives(_ model: JournalMenuModel, runtime: SWFMovieRuntime) {
        guard
            let list = runtime.node(atPath: titleListPath, from: runtime.root),
            let index = selectedIndex(runtime: runtime, atPath: titleListPath),
            let row = MenuMovieEntryList.row(at: index, of: list.object),
            let id = rowID(row)
        else {
            runtime.runtime.noteMissing(objectivesDataCall)
            return
        }
        let entry = model.entries.first { $0.id == id }
        let rows = (entry?.objectives ?? []).map(objectiveRow)
        row.assign(.object(MenuMovieEntryList.makeArray(rows, runtime: runtime)), for: "objectives")
    }

    /// The title list's selected row. Nil when nothing is selected or the row is the
    /// divider.
    public static func selectedRow(runtime: SWFMovieRuntime) -> JournalRowID? {
        guard
            let list = runtime.node(atPath: titleListPath, from: runtime.root),
            let index = selectedIndex(runtime: runtime, atPath: titleListPath),
            let row = MenuMovieEntryList.row(at: index, of: list.object)
        else {
            return nil
        }
        return rowID(row)
    }

    /// The movie's own misc row carries FormID 0 and an instance of its choice.
    private static func rowID(_ row: AS2Object) -> JournalRowID? {
        guard let quest = number("formID", of: row) else { return nil }
        let run = quest == 0 ? 0 : number("instance", of: row) ?? 0
        return JournalRowID(quest: FormID(quest), run: run)
    }

    private static func number(_ name: String, of row: AS2Object) -> UInt32? {
        guard
            case let .number(number) = row.lookup(name)?.property.value,
            number >= 0, number <= Double(UInt32.max)
        else {
            return nil
        }
        return UInt32(number)
    }

    /// Starts the Quests page as a tab change does: the page asks for its rows.
    static func startQuestsPage(runtime: SWFMovieRuntime) {
        runtime.callMovie("startPage", atPath: pagePath)
    }

    /// Shows `model` as a fresh page start. `bUpdated` is cleared first,
    /// because `startPage` asks for the rows only once per open.
    static func show(_ model: JournalMenuModel, runtime: SWFMovieRuntime) {
        registerRequests(runtime: runtime) { model }
        runtime.node(atPath: pagePath, from: runtime.root)?.object
            .assign(.boolean(false), for: "bUpdated")
        startQuestsPage(runtime: runtime)
    }
}
