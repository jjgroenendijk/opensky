// One event's pass over the story-manager tree. Branch and event nodes try
// their children until one consumes the event; a quest node starts one quest,
// or up to "num quests to run". Rules: docs/skyrim/quests/story-manager.md.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface

private typealias WalkEntry = (entry: StoryManagerNode.QuestEntry, quest: FormID)

/// The quests of one quest node, in the order they are tried.
private struct WalkRound {
    let node: ResolvedRecord<StoryManagerNode>
    let entries: [WalkEntry]
    let limit: Int
    var candidates: [WalkEntry]
    var next = 0
    var startedHere = 0
    var isRepeat = false
}

private enum WalkLevel {
    case nodes([ResolvedFormID], next: Int)
    case quests(WalkRound)
}

private enum WalkAttempt {
    case started, waits
    case rejected(StoryQuestRejection)
}

@MainActor
extension StoryManagerRuntime {
    /// A walk that can stop inside the alias fill of a quest and go on in a later frame.
    struct Walk {
        private(set) var runtime: StoryManagerRuntime
        let event: StoryEventData
        var evaluator: ConditionEvaluator
        var steps: [StoryManagerStep] = []
        var started: [FormID] = []
        private var visited: Set<ResolvedFormID> = []
        private var levels: [WalkLevel]
        /// The quest whose fill waits. Its tests passed in an earlier frame.
        private var waitingQuest: FormID?

        init(runtime: StoryManagerRuntime, event: StoryEventData) {
            self.runtime = runtime
            self.event = event
            evaluator = ConditionEvaluator(
                context: Self.context(of: runtime, event: event), tally: ConditionTally()
            )
            levels = [.nodes(runtime.story.roots(forEvent: event.event).map(\.id), next: 0)]
        }

        private static func context(
            of runtime: StoryManagerRuntime, event: StoryEventData
        ) -> ConditionContext {
            var context = runtime.context
            context.event = event
            // The story manager runs for the player's world, so Subject is the player.
            context.subject = .player
            context.target = event.actor1
            context.aliasQuest = nil
            return context
        }

        var result: StoryManagerWalk {
            StoryManagerWalk(steps: steps, startedQuests: started, tally: evaluator.tally)
        }

        /// A later frame reads the world as it is then. The random draws go on.
        mutating func refresh(_ runtime: StoryManagerRuntime) {
            self.runtime = runtime
            let random = evaluator.context.random
            evaluator.context = Self.context(of: runtime, event: event)
            evaluator.context.random = random
        }

        /// Returns false when the time ran out inside a fill, and true when the walk is over.
        mutating func run(hasTime: () -> Bool) -> Bool {
            while let level = levels.popLast() {
                switch level {
                case let .nodes(ids, next):
                    guard next < ids.count else { continue }
                    levels.append(.nodes(ids, next: next + 1))
                    enter(ids[next])
                case var .quests(round):
                    guard runRound(&round, hasTime: hasTime) else {
                        levels.append(.quests(round))
                        return false
                    }
                    if round.startedHere > 0, !round.node.record.flags.contains(.sharesEvent) {
                        note(.consumed)
                        levels = []
                    }
                }
            }
            return true
        }

        private mutating func enter(_ id: ResolvedFormID) {
            guard visited.insert(id).inserted, let node = runtime.story.nodes.record(id) else {
                return
            }
            evaluator.context.aliasQuest = nil
            evaluator.context.formIDTranslation = runtime.story.nodes.index
                .resolver(ofPlugin: node.sourcePlugin)
                .map { FormIDTranslation(source: $0, target: runtime.quests.quests.resolver) }
            guard evaluator.evaluate(node.record.conditions).isTrue else {
                note(.conditionsFailed)
                return
            }
            note(.entered)
            if node.record.kind == .quest {
                beginRound(of: node)
            } else {
                let children = ordered(
                    runtime.story.forest.children(of: id), random: node.record
                )
                levels.append(.nodes(children, next: 0))
            }
        }

        private mutating func beginRound(of node: ResolvedRecord<StoryManagerNode>) {
            let record = node.record
            let entries = record.quests.compactMap { entry in
                runtime.questFormID(entry, in: node).map { (entry: entry, quest: $0) }
            }
            if
                let max = record.maxConcurrentQuests, max > 0,
                entries.count(where: { runtime.isBusy($0.quest) }) >= Int(max)
            {
                note(.concurrentLimit)
                return
            }
            let limit = record.flags.contains(.numberOfQuestsToRun)
                ? Int(record.questsToRun ?? 1) : 1
            levels.append(.quests(WalkRound(
                node: node, entries: entries, limit: limit,
                candidates: ordered(entries, random: record)
            )))
        }

        /// Tries the quests of a node, and a second time when the node forgets its round.
        /// Returns false when a fill waits.
        private mutating func runRound(_ round: inout WalkRound, hasTime: () -> Bool) -> Bool {
            while true {
                guard tryCandidates(&round, hasTime: hasTime) else { return false }
                guard
                    round.startedHere == 0, !round.isRepeat,
                    runtime.forgetsRound(round.entries, of: round.node)
                else { return true }
                round.isRepeat = true
                round.candidates = ordered(round.entries, random: round.node.record)
                round.next = 0
            }
        }

        private mutating func tryCandidates(
            _ round: inout WalkRound, hasTime: () -> Bool
        ) -> Bool {
            while round.next < round.candidates.count {
                let candidate = round.candidates[round.next]
                if round.startedHere >= round.limit {
                    note(.questRejected(candidate.quest, .limitReached))
                } else {
                    let answer = tryStart(
                        candidate.quest, entry: candidate.entry, of: round.node, hasTime: hasTime
                    )
                    switch answer {
                    case .waits: return false
                    case let .rejected(reason): note(.questRejected(candidate.quest, reason))
                    case .started:
                        round.startedHere += 1
                        started.append(candidate.quest)
                        note(.questStarted(candidate.quest))
                    }
                }
                round.next += 1
            }
            return true
        }

        private mutating func tryStart(
            _ quest: FormID, entry: StoryManagerNode.QuestEntry,
            of node: ResolvedRecord<StoryManagerNode>, hasTime: () -> Bool
        ) -> WalkAttempt {
            let once = node.record.flags.contains(.doAllBeforeRepeating)
            if waitingQuest == quest {
                waitingQuest = nil
                if runtime.isBusy(quest) {
                    return .rejected(.alreadyRunning)
                }
            } else if let refusal = refusal(of: quest, entry: entry, node: node.id, once: once) {
                return .rejected(refusal)
            }
            do {
                if try runtime.start(quest, by: node.id, event: event, hasTime: hasTime) {
                    return .started
                }
                waitingQuest = quest
                return .waits
            } catch {
                return .rejected(.startFailed(String(describing: error)))
            }
        }

        /// Nil when the quest may start. `once` refuses a quest the story manager
        /// started before, as "do all before repeating" does.
        private mutating func refusal(
            of quest: FormID,
            entry: StoryManagerNode.QuestEntry,
            node: ResolvedFormID,
            once: Bool
        ) -> StoryQuestRejection? {
            guard let record = runtime.quests.quests.quest(quest) else { return .unknownQuest }
            if runtime.isBusy(quest) {
                return .alreadyRunning
            }
            if let state = runtime.state(of: quest), state.lastStart(by: node) != nil {
                if once || record.runsOnce {
                    return .startedBefore
                }
                if !state.hasReset(by: node, after: entry.resetHours, now: runtime.now) {
                    return .resetPending
                }
            }
            evaluator.context.aliasQuest = quest
            evaluator.context.formIDTranslation = runtime.quests.quests.translation(of: quest)
            guard evaluator.evaluate(record.storyManagerConditions).isTrue else {
                return .conditionsFailed
            }
            return nil
        }

        /// A random node draws each next item with equal chance from those left. The
        /// draws come from the condition random stream, so a seeded session repeats.
        private mutating func ordered<T>(_ items: [T], random record: StoryManagerNode) -> [T] {
            guard record.flags.contains(.random), items.count > 1 else { return items }
            var left = items
            var drawn: [T] = []
            while !left.isEmpty {
                drawn.append(left.remove(at: evaluator.context.random.percent() % left.count))
            }
            return drawn
        }

        private mutating func note(_ outcome: StoryNodeOutcome) {
            steps.append(StoryManagerStep(
                outcome: outcome
            ))
        }
    }
}
