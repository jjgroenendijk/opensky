// One event's pass over the story-manager tree. Branch and event nodes try
// their children until one consumes the event; a quest node starts one quest,
// or up to "num quests to run". Rules: docs/skyrim/quests/story-manager.md.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface

@MainActor
extension StoryManagerRuntime {
    struct Walk {
        let runtime: StoryManagerRuntime
        let event: StoryEventData
        var evaluator: ConditionEvaluator
        var steps: [StoryManagerStep] = []
        var started: [FormID] = []
        private var visited: Set<ResolvedFormID> = []

        init(runtime: StoryManagerRuntime, event: StoryEventData) {
            self.runtime = runtime
            self.event = event
            var context = runtime.context
            context.event = event
            // The story manager runs for the player's world, so Subject is the player.
            context.subject = .player
            context.target = event.actor1
            context.aliasQuest = nil
            evaluator = ConditionEvaluator(context: context, tally: ConditionTally())
        }

        /// Returns true when the event is consumed and the walk stops.
        mutating func visit(_ id: ResolvedFormID) -> Bool {
            guard visited.insert(id).inserted, let node = runtime.story.nodes.record(id) else {
                return false
            }
            evaluator.context.aliasQuest = nil
            evaluator.context.formIDTranslation = runtime.story.nodes.index
                .resolver(ofPlugin: node.sourcePlugin)
                .map { FormIDTranslation(source: $0, target: runtime.quests.quests.resolver) }
            guard evaluator.evaluate(node.record.conditions).isTrue else {
                note(.conditionsFailed)
                return false
            }
            note(.entered)
            if node.record.kind == .quest {
                return startQuests(of: node)
            }
            let children = ordered(runtime.story.forest.children(of: id), random: node.record)
            return children.contains { visit($0) }
        }

        private mutating func startQuests(
            of node: ResolvedRecord<StoryManagerNode>
        ) -> Bool {
            let record = node.record
            let entries = record.quests.compactMap { entry in
                runtime.questFormID(entry, in: node).map { (entry: entry, quest: $0) }
            }
            if
                let max = record.maxConcurrentQuests, max > 0,
                entries.count(where: { runtime.isBusy($0.quest) }) >= Int(max)
            {
                note(.concurrentLimit)
                return false
            }
            let limit = record.flags.contains(.numberOfQuestsToRun)
                ? Int(record.questsToRun ?? 1) : 1
            var startedHere = startRound(entries, of: node, limit: limit)
            if startedHere == 0, runtime.forgetsRound(entries, of: node) {
                startedHere = startRound(entries, of: node, limit: limit)
            }
            guard startedHere > 0, !record.flags.contains(.sharesEvent) else { return false }
            note(.consumed)
            return true
        }

        /// One pass over the node's quests. Returns how many started.
        private mutating func startRound(
            _ entries: [(entry: StoryManagerNode.QuestEntry, quest: FormID)],
            of node: ResolvedRecord<StoryManagerNode>,
            limit: Int
        ) -> Int {
            let record = node.record
            var startedHere = 0
            for candidate in ordered(entries, random: record) {
                guard startedHere < limit else {
                    note(.questRejected(candidate.quest, .limitReached))
                    continue
                }
                let rejection = tryStart(
                    candidate.quest, entry: candidate.entry, node: node.id,
                    once: record.flags.contains(.doAllBeforeRepeating)
                )
                if let rejection {
                    note(.questRejected(candidate.quest, rejection))
                } else {
                    startedHere += 1
                    started.append(candidate.quest)
                    note(.questStarted(candidate.quest))
                }
            }
            return startedHere
        }

        /// Nil when the quest started. `once` refuses a quest the story manager
        /// started before, as "do all before repeating" does.
        private mutating func tryStart(
            _ quest: FormID,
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
            do {
                try runtime.start(quest, by: node, event: event)
                return nil
            } catch {
                return .startFailed(String(describing: error))
            }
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
