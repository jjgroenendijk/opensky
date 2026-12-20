// The shell of the journal: the quest the readout names, the quest mutations its
// controls run, and the quest list its readouts show. The page model and the
// movie stay in the app, because they live in `OpenSkyMenus`.
// See docs/opensky/core/coordinators.md and docs/skyrim/ui/journal.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyQuestsInterface

/// Reads and changes quest state for the journal through `JournalWorld`.
/// Without a quest runtime every control refuses with a stated reason.
@MainActor
public final class JournalCoordinator {
    /// As typed into the readout.
    var editorID = ""
    /// Kept across readout refreshes, so the user sees what they just did.
    public var lastOutcome: String?
    private var cachedStrings: LocalizedStrings?
    private var stringsResolved = false

    let world: any JournalWorld

    public init(world: any JournalWorld) {
        self.world = world
    }

    public var runtime: QuestRuntime? {
        world.questRuntime
    }

    /// Plugin string tables, loaded on first use.
    public var strings: LocalizedStrings? {
        if !stringsResolved {
            stringsResolved = true
            cachedStrings = world.loadStrings()
        }
        return cachedStrings
    }

    public var selectedEditorID: String {
        editorID.trimmingCharacters(in: .whitespaces)
    }

    var questEditorIDs: [String] {
        runtime?.quests.journalQuests().compactMap(\.editorID) ?? []
    }

    /// Every journal quest whose state reads.
    public func entries() -> [JournalQuestStatus] {
        guard let runtime else { return [] }
        return runtime.quests.journalQuests().compactMap { quest in
            attempt { try runtime.state(of: quest.formID) }.map {
                JournalQuestStatus(quest: quest, state: $0)
            }
        }
    }

    func selectedEntry() -> JournalQuestStatus? {
        let editorID = selectedEditorID
        guard
            !editorID.isEmpty,
            let runtime,
            let quest = runtime.quests.quest(editorID: editorID),
            let state = attempt({ try runtime.state(of: quest.formID) })
        else {
            return nil
        }
        return JournalQuestStatus(quest: quest, state: state)
    }

    // MARK: - Mutations

    /// Each returns true when the change ran, refused or not, so the caller
    /// rebuilds the page.
    @discardableResult
    func startSelectedQuest() -> Bool {
        applyChange("start") { runtime, formID in
            let state = try runtime.startQuest(formID)
            return "started, stage \(state.currentStage.map(String.init) ?? "none")"
        }
    }

    @discardableResult
    func stopSelectedQuest() -> Bool {
        applyChange("stop") { runtime, formID in
            _ = try runtime.stopQuest(formID)
            return "stopped, aliases cleared"
        }
    }

    @discardableResult
    func setSelectedQuestStage(_ index: Int) -> Bool {
        guard let stage = UInt16(exactly: index) else {
            lastOutcome = "stage \(index) is not a stage index"
            return false
        }
        return applyChange("set stage \(stage)") { runtime, formID in
            let state = try runtime.setStage(stage, on: formID)
            return "stage \(stage) reached, current \(state.stageValue)"
        }
    }

    @discardableResult
    func setSelectedQuestObjective(_ index: Int, displayed: Bool) -> Bool {
        guard let objective = UInt16(exactly: index) else {
            lastOutcome = "objective \(index) is not an objective index"
            return false
        }
        return applyChange("objective \(objective)") { runtime, formID in
            _ = try runtime.setObjectiveDisplayed(objective, displayed, on: formID)
            return "objective \(objective) \(displayed ? "displayed" : "hidden")"
        }
    }

    /// Flips tracking of a running quest. Nil when it does not run, which the
    /// movie reads as "no change".
    @discardableResult
    public func toggleTracking(_ id: FormID) -> Bool? {
        guard
            let runtime,
            attempt({ try runtime.state(of: id) })?.isRunning == true else { return nil }
        let tracked = !runtime.isTracked(id)
        runtime.setTracked(id, tracked)
        let name = runtime.quests.quest(id)?.editorID ?? id.description
        lastOutcome = "\(name): \(tracked ? "tracked" : "not tracked")"
        return tracked
    }

    /// The journal's misc row: shows or hides the targets of every misc quest.
    public func setShowsMiscObjectives(_ shows: Bool) {
        guard let runtime else { return }
        runtime.setShowsMiscObjectives(shows)
        lastOutcome = "misc objectives: \(shows ? "shown" : "hidden")"
    }

    /// A `QuestError` is a stated outcome, never a thrown error out of a
    /// control action.
    private func applyChange(
        _ label: String,
        _ change: (QuestRuntime, FormID) throws -> String
    ) -> Bool {
        guard let runtime else {
            lastOutcome = "\(label): no quest index loaded"
            return false
        }
        let editorID = selectedEditorID
        guard let quest = runtime.quests.quest(editorID: editorID) else {
            lastOutcome = editorID.isEmpty
                ? "\(label): no quest selected"
                : "\(label): no loaded plugin defines \(editorID)"
            return false
        }
        do {
            lastOutcome = try "\(quest.editorID ?? editorID): " + change(runtime, quest.formID)
        } catch {
            lastOutcome = "\(label) refused: \(String(describing: error))"
        }
        return true
    }
}
