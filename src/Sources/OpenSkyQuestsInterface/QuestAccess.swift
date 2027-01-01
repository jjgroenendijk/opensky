// The seam scripts and the journal menu reach quests through. `QuestRuntime`
// conforms, and the composition root hands it over as this protocol.

public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Quest stages, objectives, and aliases over the world-state store.
@MainActor
public protocol QuestAccess {
    /// Plugin-side index every mutation validates against and takes its
    /// session-stable keys from.
    var quests: QuestStore { get }

    /// The quest's effective state: its runtime component when it has one, its
    /// re-derived plugin baseline when it does not.
    ///
    /// - Throws: `QuestError.unknownQuest` when no loaded plugin defines it,
    ///   `QuestError.unresolvedQuestKey` when its FormID does not resolve.
    func state(of id: FormID) throws -> QuestRuntimeState

    /// Every quest whose effective state is running, with the key its state is filed
    /// under, in editor-ID order. Papyrus instantiates scripts for this set.
    func runningQuests() -> [(quest: Quest, key: ReferenceKey)]

    /// The seam condition functions read quest state through: this session's
    /// runtime states over the plugin baselines.
    func resolution() -> QuestResolution

    /// Starts the quest, filling its aliases first. A non-optional alias that will
    /// not fill refuses the start. Starting a running quest writes nothing new.
    /// - Throws: `QuestError.aliasFillFailed`; nothing is written then.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    func startQuest(_ id: FormID) throws -> QuestRuntimeState

    /// Stops the quest, keeping its stages and completed flag but clearing its
    /// aliases. Stopping a quest that is not running is a no-op.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    func stopQuest(_ id: FormID) throws -> QuestRuntimeState

    /// Flags the quest completed and leaves it running, as `CompleteQuest()` does.
    /// - Throws: `QuestError.questNotRunning` for a quest that is not running.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    func completeQuest(_ id: FormID) throws -> QuestRuntimeState

    /// Records `index` as reached. Setting a lower stage marks it done but keeps the
    /// current stage. A stopped quest
    /// starts. The first time, the passing stage
    /// `items` write the log entry and apply Complete Quest and Fail Quest.
    /// - Throws: `QuestError.unknownStage`, `QuestError.aliasFillFailed`.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    func setStage(_ index: UInt16, on id: FormID, items: [Int]?) throws -> QuestRuntimeState

    /// Flags every shown objective failed, completed ones too.
    @discardableResult
    func failAllObjectives(on id: FormID) throws -> QuestRuntimeState

    /// Shows or hides one objective in the journal.
    ///
    /// - Throws: `QuestError.unknownObjective`.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    func setObjectiveDisplayed(
        _ index: UInt16,
        _ isDisplayed: Bool,
        on id: FormID
    ) throws -> QuestRuntimeState

    /// Flags one objective completed, or clears that flag.
    ///
    /// - Throws: `QuestError.unknownObjective`.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    func setObjectiveCompleted(
        _ index: UInt16,
        _ isCompleted: Bool,
        on id: FormID
    ) throws -> QuestRuntimeState

    /// Flags one objective failed, or clears that flag.
    ///
    /// - Throws: `QuestError.unknownObjective`.
    /// - Returns: the state as stored afterwards.
    @discardableResult
    func setObjectiveFailed(
        _ index: UInt16,
        _ isFailed: Bool,
        on id: FormID
    ) throws -> QuestRuntimeState

    /// Filled aliases of the quest `id` names. An untouched or stopped quest
    /// reads as the empty table rather than as nil, exactly as an untouched
    /// objective reads as all-false.
    ///
    /// - Throws: `QuestError.unknownQuest`, `QuestError.unresolvedQuestKey`.
    func aliasState(of id: FormID) throws -> QuestAliasState

    /// The seam conditions read alias fills through, built the same way
    /// `resolution()` builds the quest-state seam.
    func aliasResolution() -> QuestAliasResolution

    /// Fills `quest`'s aliases and stores the table, unless a non-optional alias
    /// could not be filled. A second start on a running quest does not refill.
    /// - Throws: `QuestError.aliasFillFailed`; nothing is written then.
    /// - Returns: the table as stored, and why any alias stayed empty.
    @discardableResult
    func fillAliases(of quest: Quest, key: ReferenceKey) throws -> QuestAliasFillResult

    /// Puts `reference` in one reference alias, or empties the alias for nil, as
    /// `ForceRefTo` and `Clear` do.
    /// - Throws: `QuestError.unknownQuest`, `QuestError.unknownAlias`.
    @discardableResult
    func forceAlias(_ aliasID: UInt32, to reference: ReferenceKey?, on id: FormID) throws
        -> QuestAliasState

    /// Puts `location` in one location alias, or empties it for nil.
    /// - Throws: `QuestError.unknownQuest`, `QuestError.unknownAlias`.
    @discardableResult
    func forceLocationAlias(_ aliasID: UInt32, to location: ResolvedFormID?, on id: FormID)
        throws -> QuestAliasState

    /// Whether the player tracks the quest: its targets show on the compass and map.
    func isTracked(_ id: FormID) -> Bool
    func setTracked(_ id: FormID, _ isTracked: Bool)

    /// The quest rows of the journal page, newest first
    /// (docs/skyrim/ui/journal.md#what-a-row-shows).
    func journalRows() -> [QuestJournalRow]

    /// The journal's "Miscellaneous" row: one switch for the targets of every misc
    /// quest, on for a new game (docs/skyrim/quests/tracking.md#the-misc-switch).
    var showsMiscObjectives: Bool { get }

    /// Puts a start request for a stopped quest in the queue, or adds `stage` to the
    /// request that already waits (docs/skyrim/quests/start-and-stop.md).
    @discardableResult
    func queueStart(_ id: FormID, stage: UInt16?) throws -> QuestRuntimeState

    /// The quests whose start or stop goes on, oldest request first.
    func pendingStarts() -> [QuestPendingStart]

    /// Fills the aliases of a quest and resets it. A required alias that stays empty
    /// drops the request and the aliases. `event` is the story event that starts it.
    /// - Throws: `QuestError.aliasFillFailed`.
    @discardableResult
    func prepareStart(_ id: FormID, event: StoryEventData?) throws -> QuestRuntimeState
    /// The place behind everything in the priority line of the quest queue.
    var nextQueueOrder: UInt32 { get }
    /// The same with a time budget. False when the time ran out; the next call goes on from
    /// the same place (docs/skyrim/quests/start-and-stop.md#the-time-budget).
    func continueStart(
        _ id: FormID, event: StoryEventData?, hasTime: () -> Bool
    ) throws -> Bool

    /// Whether a quest that holds no alias would fail its fill now. Nothing is stored.
    func fillWouldFail(_ id: FormID) -> Bool

    /// Lets the start-up stages of a prepared quest run.
    @discardableResult
    func beginStartUp(_ id: FormID) throws -> QuestRuntimeState

    /// Ends the start: scripts see a running quest from here.
    @discardableResult
    func finishStart(_ id: FormID) throws -> QuestRuntimeState

    /// `Stop()`: clears the running mark of a quest that runs or starts. The aliases stay.
    @discardableResult
    func requestStop(_ id: FormID) throws -> QuestRuntimeState

    /// Clears stages, objectives, and the completed and failed flags, then stops a running
    /// quest or starts a stopped start-game one, without an alias fill.
    @discardableResult
    func resetQuest(_ id: FormID) throws -> QuestRuntimeState

    /// Begins the shut-down, and answers the shut-down stages to set, in stage order.
    @discardableResult
    func beginShutDown(_ id: FormID) throws -> [UInt16]

    /// Ends the stop: the aliases empty and the text data of the run goes.
    @discardableResult
    func finishStop(_ id: FormID) throws -> QuestRuntimeState

    /// Refreshes the quest's own copy of a text global. True when it had a copy.
    func textGlobalValue(_ global: FormID, on id: FormID) -> Float?
    func updateInstanceGlobal(_ global: FormID, on id: FormID) throws -> Bool
    /// The base object a "stores text" alias stored in this run, for `<Alias=...>` text.
    func storedAliasObject(alias aliasID: UInt32, in id: FormID) -> FormID?
}

/// One quest whose start or stop is on its way.
nonisolated public struct QuestPendingStart: Sendable {
    public let quest: Quest
    public let key: ReferenceKey
    public let start: QuestStartState

    public init(quest: Quest, key: ReferenceKey, start: QuestStartState) {
        self.quest = quest
        self.key = key
        self.start = start
    }
}

extension QuestAccess {
    /// Sets a stage with the items no condition decided (`Quest.Stage.defaultItems`).
    @discardableResult
    func setStage(_ index: UInt16, on id: FormID) throws -> QuestRuntimeState {
        try setStage(index, on: id, items: nil)
    }

    /// Shows one objective in the journal.
    @discardableResult
    func setObjectiveDisplayed(_ index: UInt16, on id: FormID) throws -> QuestRuntimeState {
        try setObjectiveDisplayed(index, true, on: id)
    }

    /// Flags one objective completed.
    @discardableResult
    func setObjectiveCompleted(_ index: UInt16, on id: FormID) throws -> QuestRuntimeState {
        try setObjectiveCompleted(index, true, on: id)
    }
}
