// Dialogue selection: what a speaker has to say right now. It sits beside
// `WorldStateStore` rather than in it, because the store knows nothing about
// records. Inside a topic the first INFO in file order whose conditions pass wins,
// unless it starts a Random stack. The selection rules are in docs/skyrim/dialogue/runtime.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyDialogueInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyQuestsInterface
public import OpenSkyWorldState

/// Reads dialogue selection and writes said-state on top of a
/// `WorldStateStore`.
@MainActor
public struct DialogueRuntime: DialogueAccess {
    public let store: WorldStateStore
    /// Plugin-side index every selection reads and every mutation takes its
    /// session-stable keys from.
    public let dialogue: DialogueStore
    /// Quest state seam, so "is the owning quest running" is answered by the
    /// same resolution the condition functions read rather than by a second
    /// path into the store.
    public var questStates: QuestResolution
    /// Everything a condition may read. Selection overrides `subject`, `target`
    /// and `aliasQuest` per response and leaves the rest alone. Built on the first
    /// read, so a runtime that evaluates no condition does not build every view.
    var context: ConditionContext {
        get { contextOverride ?? contextSource.context }
        set { contextOverride = newValue }
    }

    /// The filled quest aliases, which scene actors resolve through without a context.
    public var aliases: QuestAliasResolution
    /// Where a chosen response's result scripts go. Nil in a session with no
    /// script runtime, in which case the fragments a response declares are
    /// counted as unrun rather than silently dropped.
    public var fragments: (any DialogueFragmentDispatching)?
    /// Picks one of `count` stacked Random responses. Tests fix it.
    var randomPick: @MainActor (Int) -> Int = {
        let stream = RandomStream(seed: 0x5049_434B)
        return { stream.int(below: $0) }
    }()

    private let contextSource: LazyConditionContext
    private var contextOverride: ConditionContext?

    init(
        store: WorldStateStore,
        dialogue: DialogueStore,
        questStates: QuestResolution,
        aliases: QuestAliasResolution,
        fragments: (any DialogueFragmentDispatching)?,
        context: @escaping () -> ConditionContext
    ) {
        self.store = store
        self.dialogue = dialogue
        self.questStates = questStates
        self.aliases = aliases
        self.fragments = fragments
        contextSource = LazyConditionContext(context)
    }

    public init(
        store: WorldStateStore,
        dialogue: DialogueStore,
        questStates: QuestResolution = .empty,
        context: ConditionContext = ConditionContext(),
        fragments: (any DialogueFragmentDispatching)? = nil
    ) {
        self.store = store
        self.dialogue = dialogue
        self.questStates = questStates
        aliases = context.aliases
        self.fragments = fragments
        contextSource = LazyConditionContext { context }
    }

    // MARK: - Said-state

    /// Said-state of one response: its runtime component when it has one, the
    /// unsaid baseline when it does not.
    public func saidState(of id: FormID) -> DialogueRuntimeState {
        guard let key = dialogue.key(forInfo: id) else { return .unsaid }
        return store.component(DialogueRuntimeState.self, for: key) ?? .unsaid
    }

    /// Whether the response has ever been said, by anyone.
    public func hasBeenSaid(_ id: FormID) -> Bool {
        saidState(of: id).hasBeenSaid
    }

    /// Drops one response's said-state, so it reads from plugin data again. The
    /// component-level counterpart of `WorldStateStore.reset(_:)`.
    ///
    /// - Returns: true when runtime state was actually removed.
    @discardableResult
    func reset(_ id: FormID) -> Bool {
        guard let key = dialogue.key(forInfo: id) else { return false }
        return store.reset(.dialogue, for: key)
    }

    // MARK: - Selection

    /// The topics `speaker` offers the player, plus those that offered nothing. Only
    /// DIAL category 0, the player's menu; other categories are spoken elsewhere.
    /// Branches scope the list: see `DialogueRuntimeBranches.swift`.
    public func topics(for speaker: ReferenceKey) -> DialogueSelection {
        let player = dialogue.sortedTopics().filter { $0.category == .player }
        if let blocking = blockingOffer(for: speaker) {
            let offers = blockingChoices(blocking.offer, speaker: speaker)
            let offered = Set(offers.map(\.topic))
            let others = player.filter { !offered.contains($0.formID) }
                .map { scopedOut($0, reason: .blockedByBranch(blocking.branch)) }
            return DialogueSelection(offers: offers, rejected: others, tally: ConditionTally())
        }
        let selection = selectTopics(player.filter(isBranchEntry), speaker: speaker)
        let scoped = player.filter { !isBranchEntry($0) }
            .map { scopedOut($0, reason: .notBranchEntry) }
        return DialogueSelection(
            offers: selection.offers,
            rejected: selection.rejected + scoped,
            tally: selection.tally
        )
    }

    /// The context a response of `speaker` is checked in, for text that reads the same
    /// values its conditions do.
    public func conditionContext(speaker: ReferenceKey) -> ConditionContext {
        var context = context
        context.subject = speaker
        context.target = .player
        return context
    }

    /// The greeting `speaker` opens with, or nil. A blocking branch that answers
    /// greets with its starting topic. Otherwise greetings are the HELO subtype in
    /// DIAL SNAM; the highest-priority topic with a winning response wins, and ties
    /// go to FormID.
    public func greeting(for speaker: ReferenceKey) -> DialogueTopicOffer? {
        if let blocking = blockingOffer(for: speaker) {
            return blocking.offer
        }
        return selectTopics(
            dialogue.sortedTopics(subtype: "HELO"),
            speaker: speaker
        ).offers.first
    }

    /// One pass over `topics`, ordered and traced. Every topic is evaluated, even after
    /// winners, so the tally can explain why an expected line did not appear.
    func selectTopics(_ topics: [DialogueTopic], speaker: ReferenceKey) -> DialogueSelection {
        var evaluator = ConditionEvaluator(context: context, tally: ConditionTally())
        var offers: [DialogueTopicOffer] = []
        var rejected: [DialogueTopicOffer] = []
        for topic in ordered(topics) {
            let offer = consider(topic: topic, speaker: speaker, evaluator: &evaluator)
            if offer.considered.contains(where: \.isWinner) {
                offers.append(offer)
            } else {
                rejected.append(offer)
            }
        }
        return DialogueSelection(offers: offers, rejected: rejected, tally: evaluator.tally)
    }

    /// Descending priority, ascending FormID inside a priority. Sorted here
    /// rather than in the store because priority is a selection concern and the
    /// store is an index.
    private func ordered(_ topics: [DialogueTopic]) -> [DialogueTopic] {
        topics.sorted {
            $0.priority == $1.priority
                ? $0.formID.rawValue < $1.formID.rawValue
                : $0.priority > $1.priority
        }
    }

    /// Walks one topic's responses in file order. The first passing response that is
    /// not Random wins when no Random one passed before it; otherwise it only ends the
    /// run. Passing Random responses are collected up to a Random End, and one is
    /// picked. Later entries are `.notReached`. See docs/skyrim/dialogue/runtime.md.
    private func consider(
        topic: DialogueTopic,
        speaker: ReferenceKey,
        evaluator: inout ConditionEvaluator
    ) -> DialogueTopicOffer {
        let infos = dialogue.infos(for: topic.formID)
        guard isRunning(quest: topic.owningQuest) else {
            let reason = DialogueRejection.questNotRunning(topic.owningQuest ?? FormID(0))
            return DialogueTopicOffer(
                topic: topic.formID,
                info: infos.first?.formID ?? FormID(0),
                considered: infos.map {
                    DialogueInfoTrace(info: $0.formID, outcome: nil, rejection: reason)
                }
            )
        }
        let questGate = questDialogueConditions(topic, speaker: speaker, evaluator: &evaluator)
        if let questGate, !questGate.isTrue {
            return DialogueTopicOffer(
                topic: topic.formID,
                info: infos.first?.formID ?? FormID(0),
                considered: infos.map {
                    DialogueInfoTrace(
                        info: $0.formID, outcome: questGate, rejection: .conditionsFailed
                    )
                }
            )
        }
        var traces: [DialogueInfoTrace] = []
        var stack: [Int] = []
        var isClosed = false
        for info in infos {
            guard !isClosed else {
                traces.append(DialogueInfoTrace(
                    info: info.formID,
                    outcome: nil,
                    rejection: .notReached
                ))
                continue
            }
            let trace = evaluate(info: info, topic: topic, speaker: speaker, evaluator: &evaluator)
            traces.append(trace)
            guard trace.isWinner else { continue }
            let isRandom = info.flags.contains(.random)
            isClosed = !isRandom || info.flags.contains(.randomEnd)
            if isRandom || stack.isEmpty {
                stack.append(traces.count - 1)
            } else {
                traces[traces.count - 1] = DialogueInfoTrace(
                    info: info.formID, outcome: trace.outcome, rejection: .notReached
                )
            }
        }
        if topic.doAllBeforeRepeating {
            stack = unusedInRound(stack, in: &traces)
        }
        let winner = pick(from: stack, in: &traces)
        return DialogueTopicOffer(
            topic: topic.formID,
            info: winner ?? infos.first?.formID ?? FormID(0),
            considered: traces
        )
    }

    /// "Do all before repeating": Random responses said in this round are set aside.
    /// When none is left, the round starts again with all of them.
    private func unusedInRound(_ stack: [Int], in traces: inout [DialogueInfoTrace]) -> [Int] {
        let used = stack.filter { saidState(of: traces[$0].info).usedInRound }
        guard !used.isEmpty else { return stack }
        guard used.count < stack.count else {
            for index in stack {
                let info = traces[index].info
                if let key = dialogue.key(forInfo: info) {
                    store.set(saidState(of: info).usedInRound(false), for: key)
                }
            }
            return stack
        }
        for index in used {
            let trace = traces[index]
            traces[index] = DialogueInfoTrace(
                info: trace.info, outcome: trace.outcome, rejection: .lostRandomPick
            )
        }
        return stack.filter { !used.contains($0) }
    }

    /// Keeps one stacked response as the winner and marks the others `.lostRandomPick`.
    private func pick(from stack: [Int], in traces: inout [DialogueInfoTrace]) -> FormID? {
        guard !stack.isEmpty else { return nil }
        let chosen = stack[min(max(0, randomPick(stack.count)), stack.count - 1)]
        for index in stack where index != chosen {
            let trace = traces[index]
            traces[index] = DialogueInfoTrace(
                info: trace.info, outcome: trace.outcome, rejection: .lostRandomPick
            )
        }
        return traces[chosen].info
    }

    /// One response: the say-once gate, the reset-time gate, the forced-speaker
    /// gate, then the condition list.
    private func evaluate(
        info: TopicInfo,
        topic: DialogueTopic,
        speaker: ReferenceKey,
        evaluator: inout ConditionEvaluator
    ) -> DialogueInfoTrace {
        let said = saidState(of: info.formID)
        if info.flags.contains(.sayOnce), said.hasBeenSaid {
            return DialogueInfoTrace(info: info.formID, outcome: nil, rejection: .alreadySaid)
        }
        if !said.hasReset(resetHours: info.resetHours, onDay: currentDay) {
            return DialogueInfoTrace(info: info.formID, outcome: nil, rejection: .waitingForReset)
        }
        if let forced = info.speaker, !speaks(speaker, as: forced) {
            return DialogueInfoTrace(
                info: info.formID, outcome: nil, rejection: .conditionsFailed
            )
        }
        // Only the per-response fields are written. Re-assigning the
        // whole context would reset the evaluator's random stream, and every
        // `GetRandomPercent` in one selection pass would then draw the same
        // number.
        evaluator.context.subject = speaker
        evaluator.context.target = .player
        evaluator.context.aliasQuest = topic.owningQuest
        evaluator.context.formIDTranslation = dialogue.translation(ofInfo: info.formID)
        let outcome = evaluator.evaluate(info.conditions)
        return DialogueInfoTrace(
            info: info.formID,
            outcome: outcome,
            rejection: outcome.isTrue ? nil : .conditionsFailed
        )
    }

    /// The owning quest's dialogue conditions, which every response of the
    /// quest must also pass, or nil when the quest has none. They often name
    /// the speaker's voice type or faction.
    private func questDialogueConditions(
        _ topic: DialogueTopic,
        speaker: ReferenceKey,
        evaluator: inout ConditionEvaluator
    ) -> ConditionOutcome? {
        guard
            let id = topic.owningQuest,
            let conditions = questStates.quest(id)?.dialogueConditions,
            !conditions.isEmpty
        else { return nil }
        evaluator.context.subject = speaker
        evaluator.context.target = .player
        evaluator.context.aliasQuest = id
        evaluator.context.formIDTranslation = questStates.translation(of: id)
        return evaluator.evaluate(conditions)
    }
}

/// The clock and reference reads a dialogue choice makes on its condition context.
enum DialogueContextReads {
    static func currentDay(in context: ConditionContext) -> Double? {
        context.globals.floatValue(editorID: GameClock.TimeGlobal.gameDaysPassed.editorID)
            .map(Double.init)
    }

    static func speaks(
        _ speaker: ReferenceKey, as forced: FormID, in context: ConditionContext
    ) -> Bool {
        guard let entry = context.references[speaker] else { return true }
        return ConditionFunctions.baseForm(of: entry) == forced
    }
}

extension DialogueRuntime {
    /// Selection over the topics of one `SNAM` subtype, such as `TRES` trespass lines.
    public func topics(subtype: FourCC, speaker: ReferenceKey) -> DialogueSelection {
        selectTopics(dialogue.sortedTopics(subtype: subtype), speaker: speaker)
    }

    /// Selection restricted to the topics `ids` names, which is what a chosen
    /// response's TCLT links produce.
    public func topics(linked ids: [FormID], speaker: ReferenceKey) -> DialogueSelection {
        selectTopics(ids.compactMap { dialogue.topic($0) }, speaker: speaker)
    }

    /// `GameDaysPassed`, or nil in a context with no clock.
    var currentDay: Double? {
        DialogueContextReads.currentDay(in: context)
    }

    /// Whether the topic's owning quest is running. A topic naming no quest is
    /// always available, which is what an absent QNAM means.
    func isRunning(quest id: FormID?) -> Bool {
        guard let id else { return true }
        return questStates.state(for: id)?.isRunning ?? false
    }

    /// Whether `speaker` is a placement of the NPC_ record an INFO's ANAM names. A
    /// speaker with no indexed record passes, so it is not silenced for no reason.
    private func speaks(_ speaker: ReferenceKey, as forced: FormID) -> Bool {
        DialogueContextReads.speaks(speaker, as: forced, in: context)
    }
}
