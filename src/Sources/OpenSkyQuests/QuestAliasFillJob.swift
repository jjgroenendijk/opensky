// A fill that stops when the time of the frame is used up, and goes on in a later frame.
// Rules: docs/skyrim/quests/start-and-stop.md#the-time-budget.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyQuestsInterface

/// One quest's fill and the place it got to. A save does not keep it.
nonisolated struct QuestAliasFillJob {
    private let aliases: [Quest.Alias]
    private var next = 0
    private(set) var pass: QuestAliasFillPass

    init(aliases: [Quest.Alias], pass: QuestAliasFillPass) {
        self.aliases = aliases
        self.pass = pass
    }

    /// A later frame reads the world as it is then.
    mutating func refresh(
        scope: QuestAliasSearchScope?, running: [ReferenceKey: QuestAliasState]
    ) {
        pass.scope = scope
        pass.running = running
        if pass.progress == nil {
            pass.loadedCandidates = nil
        }
    }

    /// Returns false when the time ran out and the fill must go on later. Each call gets
    /// further, also when no time is left at its start.
    mutating func run(hasTime: () -> Bool) -> Bool {
        while next < aliases.count, pass.unfilledRequired.isEmpty {
            guard pass.fill(aliases[next], hasTime: hasTime) else { return false }
            next += 1
            if next < aliases.count, pass.unfilledRequired.isEmpty, !hasTime() {
                return false
            }
        }
        return true
    }
}

/// How far a Find Matching Reference search got.
nonisolated struct QuestAliasSearchProgress {
    enum Step {
        case loaded, outside, listed, done
    }

    private(set) var step = Step.loaded
    /// The candidates of `step`.
    var round: QuestAliasMatchRound
    /// The matches of the loaded area, which step 2 lists a second time.
    private(set) var loaded: Set<ReferenceKey> = []
    private(set) var placed: [ReferenceKey] = []
    private(set) var stored: [ReferenceKey] = []

    init(candidates: [ReferenceKey]) {
        round = QuestAliasMatchRound(candidates: candidates)
    }

    /// Keeps the matches of the step that is over, and begins `step`.
    mutating func advance(to step: Step, candidates: [ReferenceKey] = []) {
        if self.step == .listed {
            stored = round.found
        } else {
            placed += round.found
        }
        if self.step == .loaded {
            loaded = Set(placed)
        }
        self.step = step
        round = QuestAliasMatchRound(candidates: candidates)
    }
}
