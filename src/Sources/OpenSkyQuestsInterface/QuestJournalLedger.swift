// The journal's own list: one entry per objective of a run, in the order the objectives
// joined it, and what the text of an older run needs.
// See docs/skyrim/ui/journal.md#what-a-row-shows.

public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// The text data of one run of a quest, kept when the quest starts again.
nonisolated public struct QuestJournalRun: Equatable, Sendable {
    public let quest: ReferenceKey
    public let number: UInt32
    public var log: QuestJournalLog?
    public var globals: [FormID: Float] = [:]
    /// The base object each "stores text" alias held, by alias ID.
    public var objects: [UInt32: FormID] = [:]

    public init(quest: ReferenceKey, number: UInt32) {
        self.quest = quest
        self.number = number
    }
}

/// Kept on the player, because it is one list over every quest.
nonisolated public struct QuestJournalLedger: WorldStateComponent, Sendable {
    public struct Entry: Equatable, Sendable {
        public let quest: ReferenceKey
        public let run: UInt32
        /// An untouched objective keeps its place, and the page does not draw it.
        public internal(set) var objective: QuestObjectiveState

        public init(quest: ReferenceKey, run: UInt32, objective: QuestObjectiveState) {
            self.quest = quest
            self.run = run
            self.objective = objective
        }
    }

    /// One row of the page: the drawn objectives of one run.
    public struct Row: Equatable, Sendable {
        public let quest: ReferenceKey
        public let run: UInt32
        public fileprivate(set) var objectives: [QuestObjectiveState]
    }

    static let entryLimit = 3000

    public static var componentKind: WorldStateComponentKind {
        .questJournalLedger
    }

    /// Oldest first.
    public private(set) var entries: [Entry]
    public private(set) var olderRuns: [QuestJournalRun]

    public init(entries: [Entry] = [], olderRuns: [QuestJournalRun] = []) {
        self.entries = entries
        self.olderRuns = olderRuns
    }

    /// Updates the entry of an objective in place, or adds one at the newest end.
    public mutating func record(
        _ objective: QuestObjectiveState, of quest: ReferenceKey, run: UInt32
    ) {
        let known = entries.firstIndex {
            $0.quest == quest && $0.run == run && $0.objective.index == objective.index
        }
        if let known {
            entries[known].objective = objective
        } else if !objective.isUntouched {
            entries.append(Entry(quest: quest, run: run, objective: objective))
            dropOldestQuests()
        }
    }

    /// Keeps the text data of a run. A run with no drawn objective has no row.
    public mutating func keep(_ run: QuestJournalRun) {
        let isDrawn = entries.contains {
            $0.quest == run.quest && $0.run == run.number && $0.objective.isDisplayed
        }
        guard isDrawn else { return }
        olderRuns.removeAll { $0.quest == run.quest && $0.number == run.number }
        olderRuns.append(run)
    }

    public func olderRun(_ number: UInt32, of quest: ReferenceKey) -> QuestJournalRun? {
        olderRuns.first { $0.quest == quest && $0.number == number }
    }

    /// The rows, newest first. The newest drawn entry gives a run its place.
    public func rows() -> [Row] {
        struct RunKey: Hashable {
            let quest: ReferenceKey
            let run: UInt32
        }
        var rows: [Row] = []
        var places: [RunKey: Int] = [:]
        for entry in entries.reversed() where entry.objective.isDisplayed {
            let key = RunKey(quest: entry.quest, run: entry.run)
            if let place = places[key] {
                rows[place].objectives.append(entry.objective)
            } else {
                places[key] = rows.count
                rows.append(Row(quest: entry.quest, run: entry.run, objectives: [entry.objective]))
            }
        }
        return rows
    }

    private mutating func dropOldestQuests() {
        while entries.count > Self.entryLimit, let oldest = entries.first?.quest {
            entries.removeAll { $0.quest == oldest }
            olderRuns.removeAll { $0.quest == oldest }
        }
    }
}

/// One quest row of the journal page.
nonisolated public struct QuestJournalRow: Sendable {
    public let quest: Quest
    /// What the row shows. An older run always reads as completed.
    public let state: QuestRuntimeState
    public let run: UInt32
    /// Set for a run before the current one.
    public let older: QuestJournalRun?

    public init(
        quest: Quest, state: QuestRuntimeState, run: UInt32, older: QuestJournalRun? = nil
    ) {
        self.quest = quest
        self.state = state
        self.run = run
        self.older = older
    }
}

nonisolated extension WorldStateComponentKind {
    public static let questJournalLedger = Self(
        rawValue: "questJournalLedger", order: 71, affectsCellBuild: false
    )
}
