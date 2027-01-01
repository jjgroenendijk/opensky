// The story-manager walk: an event fires, its SMEN nodes are walked in sibling
// order, node conditions pass or fail against the event data, and quest nodes
// start quests. Rules and sources: docs/skyrim/quests/story-manager.md.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyQuestsInterface
public import OpenSkyWorldState

/// Starts a quest the story manager or the session start picked. The app conforms,
/// so scripts attach and fragments run; without one the quest runtime starts it alone.
@MainActor
public protocol QuestStarting: AnyObject {
    func startQuest(_ quest: FormID, event: StoryEventData?) throws
    /// Starts a quest for an event within a time budget. False when its fill must go on in
    /// a later call.
    func continueQuestStart(
        _ quest: FormID, event: StoryEventData, hasTime: () -> Bool
    ) throws -> Bool
}

@MainActor
public struct StoryManagerRuntime {
    let store: WorldStateStore
    let quests: QuestRuntime
    public let story: StoryManagerStore
    var context: ConditionContext
    weak var starter: (any QuestStarting)?

    init(
        store: WorldStateStore,
        quests: QuestRuntime,
        story: StoryManagerStore,
        context: ConditionContext,
        starter: (any QuestStarting)? = nil
    ) {
        self.store = store
        self.quests = quests
        self.story = story
        self.context = context
        self.starter = starter
    }

    /// What the story manager remembers about `quest`, or nil when it never started it.
    func state(of quest: FormID) -> StoryManagerQuestState? {
        quests.quests.key(for: quest)
            .flatMap { store.component(StoryManagerQuestState.self, for: $0) }
    }

    /// Fires one event and starts the quests its tree picks.
    @discardableResult
    public func fire(_ event: StoryEventData) -> StoryManagerWalk {
        var walk = Walk(runtime: self, event: event)
        _ = walk.run { true }
        return walk.result
    }

    /// The quest-store FormID of a quest entry, or nil outside the quest store's plugin.
    func questFormID(
        _ entry: StoryManagerNode.QuestEntry,
        in node: ResolvedRecord<StoryManagerNode>
    ) -> FormID? {
        guard
            let resolved = story.nodes.index.resolvedID(
                entry.quest,
                fromPlugin: node.sourcePlugin
            )
        else { return nil }
        return quests.quests.resolver.localFormID(of: resolved)
    }

    var now: Double {
        context.clock?.totalGameSeconds ?? 0
    }

    /// Whether the quest starts, runs, or stops, so no node may start it.
    func isBusy(_ quest: FormID) -> Bool {
        attempt { try quests.state(of: quest).isBusy } ?? false
    }

    /// When `node` last started `quest`, or nil when it never did.
    func lastStart(of quest: FormID, by node: ResolvedFormID) -> Double? {
        state(of: quest)?.lastStart(by: node)
    }

    /// A "do all before repeating" node whose quests all started, and none of which
    /// waits to reset, forgets those starts. True when it forgot any.
    func forgetsRound(
        _ entries: [(entry: StoryManagerNode.QuestEntry, quest: FormID)],
        of node: ResolvedRecord<StoryManagerNode>
    ) -> Bool {
        let record = node.record
        guard record.flags.contains(.doAllBeforeRepeating) else { return false }
        let begun = entries.filter { lastStart(of: $0.quest, by: node.id) != nil }
        guard !begun.isEmpty, begun.allSatisfy({ $0.entry.resetHours <= 0 }) else { return false }
        for key in begun.compactMap({ quests.quests.key(for: $0.quest) }) {
            guard
                let state = store.component(StoryManagerQuestState.self, for: key)?
                    .forgetting(node.id)
            else { continue }
            if state.isEmpty {
                store.reset(.storyManager, for: key)
            } else {
                store.set(state, for: key)
            }
        }
        return true
    }

    /// Starts one quest, and records the time for its node once the aliases have filled.
    /// False when the fill waits for a later frame.
    func start(
        _ quest: FormID, by node: ResolvedFormID, event: StoryEventData, hasTime: () -> Bool
    ) throws -> Bool {
        if let starter {
            guard try starter.continueQuestStart(quest, event: event, hasTime: hasTime) else {
                return false
            }
        } else {
            guard try quests.fillForStart(quest, event: event, hasTime: hasTime) else {
                return false
            }
            try quests.startQuestWithStartUpStage(quest, event: event)
        }
        guard let key = quests.quests.key(for: quest) else { return true }
        let previous = store.component(StoryManagerQuestState.self, for: key)
            ?? StoryManagerQuestState(starts: [:])
        store.set(previous.started(by: node, at: now), for: key)
        return true
    }
}
