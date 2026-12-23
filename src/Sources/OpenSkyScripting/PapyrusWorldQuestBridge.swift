// The quest half of the native-to-world seam, in `ReferenceKey` terms;
// `QuestStore` maps keys to FormIDs. Failures are thrown `QuestError`s, which
// the tally shows.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyQuestsInterface

/// Failures the seam itself reports, as opposed to the `QuestError`s the quest
/// layer throws once a quest has been named.
nonisolated enum PapyrusQuestBridgeError: Error, Equatable {
    /// The session has no quest index behind it — a synthetic scene, or an
    /// install whose plugins carry no QUST group. Distinct from
    /// `QuestError.unknownQuest`, which means the index exists and does not
    /// define this quest.
    case noQuestData
}

/// Quest state and mutations a Papyrus native may perform.
@MainActor
public protocol PapyrusWorldQuestBridge: Sendable {
    /// Effective state of the quest `key` names: its runtime component when it
    /// has one, its plugin baseline when it does not.
    func questState(for key: ReferenceKey) throws -> QuestRuntimeState

    /// Queues the start of a stopped quest, as a script call does. `stage` is set once
    /// the quest runs.
    func requestQuestStart(
        for key: ReferenceKey, stage: UInt16?
    ) throws -> PapyrusQuestStartAnswer

    /// Asks the quest to stop. The shut-down follows at the next quest update.
    func stopQuest(for key: ReferenceKey) throws

    /// Flags the quest completed, leaving it running.
    func completeQuest(for key: ReferenceKey) throws

    /// Refreshes the quest's own copy of a text global. True when it had a copy.
    func updateInstanceGlobal(_ global: ReferenceKey, for key: ReferenceKey) throws -> Bool

    /// Sets one stage and runs that stage's fragments.
    ///
    /// - Returns: true when the stage was set, which is
    ///   `bool Function SetCurrentStageID(int)`'s return value.
    @discardableResult
    func setQuestStage(_ stage: UInt16, for key: ReferenceKey) throws -> Bool

    /// `Quest.Reset()`: clears the progress, and stops or starts the quest by its flags.
    func resetQuest(for key: ReferenceKey) throws

    /// The quest's own tracked flag, which the journal draws its targets by.
    func isQuestTracked(_ key: ReferenceKey) throws -> Bool
    func setQuestTracked(_ isTracked: Bool, for key: ReferenceKey) throws

    /// Whether the record has an alias with this number.
    func questHasAlias(_ aliasID: UInt32, on key: ReferenceKey) throws -> Bool

    /// Flags every shown objective failed, completed ones too.
    func failAllQuestObjectives(for key: ReferenceKey) throws

    /// Shows or hides one journal objective.
    func setQuestObjectiveDisplayed(
        _ objective: UInt16, _ isDisplayed: Bool, for key: ReferenceKey
    ) throws

    /// Flags one objective completed, or clears that flag.
    func setQuestObjectiveCompleted(
        _ objective: UInt16, _ isCompleted: Bool, for key: ReferenceKey
    ) throws

    /// Flags one objective failed, or clears that flag.
    func setQuestObjectiveFailed(
        _ objective: UInt16, _ isFailed: Bool, for key: ReferenceKey
    ) throws

    /// `Game.IncrementStat`. False for a name outside the misc stat list.
    @discardableResult
    func incrementStat(_ name: String, by amount: Int32) -> Bool
    /// `Game.QueryStat`: 0 for a stat never counted or not in the list.
    func queryStat(_ name: String) -> Int32
}
