// Moves quest starts and stops through their phases, one frame at a time, and wakes the
// scripts that wait for them. See docs/skyrim/quests/start-and-stop.md.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface

/// What a script's start request got.
nonisolated public enum PapyrusQuestStartAnswer: Equatable, Sendable {
    /// The call returns this value at once; nothing was queued.
    case answered(Bool)
    /// The call fails with this log line and returns false.
    case refused(String)
    /// The request waits in the queue.
    case queued
    /// The quest is stopping. The call returns true when the stop ends.
    case waitsForStop
}

@MainActor
extension PapyrusWorldStateBridge.QuestScripts {
    static let eventScopedError = "attempting to start event scoped quest outside of story manager"

    /// Queues the start of a stopped quest. `stage` is set once it runs. A quest that stops
    /// makes the caller wait for the end of the stop instead.
    public func requestQuestStart(
        for key: ReferenceKey, stage: UInt16?
    ) throws -> PapyrusQuestStartAnswer {
        let resolved = try resolveQuest(key)
        let id = resolved.quest.formID
        let state = try resolved.runtime.state(of: id)
        if state.isRunning {
            return .answered(true)
        }
        if !state.isStarting, resolved.quest.event != nil {
            return .refused(Self.eventScopedError)
        }
        if state.awaitsStop {
            guard !resolved.quest.runsOnce else { return .answered(false) }
            if stage == nil {
                bridge.world?.questRestarts.insert(key)
            }
            bridge.world?.stoppingStartRequests.insert(key)
            return .waitsForStop
        }
        if !state.awaitsStart, resolved.quest.runsOnce, state.start.hasRun {
            return .answered(false)
        }
        try resolved.runtime.queueStart(id, stage: stage)
        bridge.ports.story?.sendStoryEvent(.questStart(id), answer: nil)
        return .queued
    }

    /// Moves each queued start one phase on, then lets the story manager walk the events
    /// that wait. A quest that filled its aliases in this call waits for the next call
    /// before its start-up stages run.
    func advanceQueuedStarts() {
        guard let runtime = bridge.questRuntime else { return }
        let queue = bridge.ports.story?.storyQueue
        queue?.beginQueueFrame()
        beginPhases(runtime: runtime)
        refuseHopelessStarts(runtime: runtime)
        queue?.dropOutrankedWalk()
        runQueue(queue, runtime: runtime)
    }

    /// Runs the whole queue with no time budget, after the player was placed
    /// (docs/skyrim/quests/start-and-stop.md#the-time-budget).
    func emptyQueue() {
        guard let runtime = bridge.questRuntime else { return }
        guard let queue = bridge.ports.story?.storyQueue else {
            runQueue(nil, runtime: runtime)
            return
        }
        queue.withoutBudget {
            repeat {
                runQueue(queue, runtime: runtime)
            } while queue.queuedEventCount > 0 || firstQueuedStart(runtime) != nil
        }
    }

    private func firstQueuedStart(_ runtime: any QuestAccess) -> QuestPendingStart? {
        runtime.pendingStarts().first { $0.start.phase == .queued }
    }

    /// Script starts and priority events go first, by age. Entries that this work adds wait.
    private func runQueue(_ queue: (any PapyrusStoryQueue)?, runtime: any QuestAccess) {
        let end = runtime.nextQueueOrder
        while true {
            let start = firstQueuedStart(runtime).flatMap { $0.start.order < end ? $0 : nil }
            let event = queue?.nextPriorityOrder.flatMap { $0 < end ? $0 : nil }
            if let start, event.map({ start.start.order < $0 }) ?? true {
                guard goOn(with: start, queue: queue, runtime: runtime) else { return }
            } else if event != nil, let queue {
                guard queue.walkPriorityEvent() else { return }
            } else {
                break
            }
            guard queue?.queueHasTime ?? true else { return }
        }
        queue?.walkQueue()
    }

    /// Fills the aliases of a queued start. False when the fill waits for a later frame.
    private func goOn(
        with entry: QuestPendingStart, queue: (any PapyrusStoryQueue)?, runtime: any QuestAccess
    ) -> Bool {
        do {
            return try runtime.continueStart(entry.quest.formID, event: nil) {
                queue?.queueHasTime ?? true
            }
        } catch {
            bridge.runState.questAliasFillFailures += 1
            bridge.world?.questRuns.answerStartWaits(of: entry.key, started: false)
            return true
        }
    }

    /// Starts and stops go on while a menu pauses the game; the queue does not
    /// (docs/skyrim/quests/start-and-stop.md#the-queue).
    func advancePhases() {
        guard let runtime = bridge.questRuntime else { return }
        beginPhases(runtime: runtime)
        finishQuestStartUps()
    }

    private func beginPhases(runtime: any QuestAccess) {
        for entry in runtime.pendingStarts() {
            switch entry.start.phase {
            case .prepared: beginStartUp(entry, runtime: runtime)
            case .startUpStopped: beginShutDown(entry, runtime: runtime)
            default: break
            }
        }
    }

    /// The queue tries the fill of a stopping quest that holds no alias. When a required
    /// alias fails, the waiting `Start()` answers false; otherwise the request is dropped.
    private func refuseHopelessStarts(runtime: any QuestAccess) {
        guard let world = bridge.world else { return }
        let requests = world.stoppingStartRequests.sorted()
        world.stoppingStartRequests = []
        for key in requests {
            guard
                let quest = runtime.quests.quest(key: key),
                attempt({ try runtime.state(of: quest.formID) })?.awaitsStop == true,
                runtime.fillWouldFail(quest.formID)
            else { continue }
            world.questRuns.answerStartWaits(of: key, started: false)
        }
    }

    /// Ends each start and each stop whose fragments have all run, and answers the scripts
    /// that wait for it.
    func finishQuestStartUps() {
        guard let runtime = bridge.questRuntime, let world = bridge.world else { return }
        for entry in runtime.pendingStarts() where entry.start.phase == .startUp {
            guard !world.questRuns.hasPhaseFragments(of: entry.key) else { continue }
            let id = entry.quest.formID
            guard attempt({ try runtime.finishStart(id) }) != nil else { continue }
            bridge.natives.story.questStarted?(id)
            for stage in entry.start.stages {
                _ = attempt { try setQuestStage(stage, for: entry.key) }
            }
            world.questRuns.answerStartWaits(of: entry.key, started: true)
        }
        advanceStops(runtime: runtime, world: world)
    }

    /// The shut-down stages of a stop run here, in the frame of the `Stop()` call, and the
    /// stop ends once their fragments have run.
    private func advanceStops(runtime: any QuestAccess, world: PapyrusWorldRuntime) {
        for entry in runtime.pendingStarts() where entry.start.phase == .stopRequested {
            beginShutDown(entry, runtime: runtime)
        }
        for entry in runtime.pendingStarts() where entry.start.phase == .shutDown {
            guard
                !world.questRuns.hasPhaseFragments(of: entry.key),
                attempt({ try runtime.finishStop(entry.quest.formID) }) != nil else { continue }
            world.aliasResolution = runtime.aliasResolution()
            bridge.questScripts.endRun(of: entry.key)
            world.questRuns.answerStartWaits(of: entry.key, started: true)
        }
        // A `Start()` during the stop holds only when the stop ended in the same frame.
        let restarts = world.questRestarts.sorted()
        world.questRestarts = []
        for key in restarts {
            guard
                let quest = runtime.quests.quest(key: key),
                let state = attempt({ try runtime.state(of: quest.formID) }),
                !state.isBusy, !(quest.runsOnce && state.start.hasRun)
            else { continue }
            _ = attempt { try runtime.queueStart(quest.formID, stage: nil) }
        }
    }

    func beginShutDown(_ entry: QuestPendingStart, runtime: any QuestAccess) {
        let stages = attempt { try runtime.beginShutDown(entry.quest.formID) } ?? []
        for stage in stages {
            _ = attempt { try setQuestStage(stage, for: entry.key) }
        }
    }

    private func beginStartUp(_ entry: QuestPendingStart, runtime: any QuestAccess) {
        let (quest, key) = (entry.quest, entry.key)
        guard attempt({ try runtime.beginStartUp(quest.formID) }) != nil else { return }
        attachQuestScripts(quest, key: key, resets: !quest.runsOnce)
        if let event = entry.start.event {
            bridge.storyEvents.queueStoryStartEvent(quest: quest.formID, event: event)
        }
        for stage in quest.startUpStages {
            _ = attempt { try setQuestStage(stage, for: key) }
        }
    }
}

extension PapyrusWorldRuntime.QuestScriptRuns {
    /// Suspends the calling script until the queued start of `quest` ends. A call that
    /// also set a stage then waits for that stage's fragments.
    func awaitQuestStart(of quest: ReferenceKey, thenFragments: Bool) -> PapyrusNativeResult {
        let token = world.nextLatentQuestToken
        world.nextLatentQuestToken &+= 1
        world.latentQuestWaits.append(PapyrusLatentQuestWait(
            token: token, quest: quest, value: .boolean(true),
            start: thenFragments ? .thenFragments : .only
        ))
        return .suspended(.external(token))
    }

    /// Suspends the calling script until the walk of the event that `send` queues is done.
    /// `send` returns the event's number, by which a save names it.
    func awaitStoryWalk(_ send: (@escaping (Bool) -> Void) -> UInt64) -> PapyrusNativeResult {
        .suspended(.external(storyWalkToken(send)))
    }

    /// A new token that the walk of the event answers.
    func storyWalkToken(_ send: (@escaping (Bool) -> Void) -> UInt64) -> UInt64 {
        let token = world.nextLatentQuestToken
        world.nextLatentQuestToken &+= 1
        world.storyWalkWaits[token] = send { [weak world] started in
            guard world?.storyWalkWaits.removeValue(forKey: token) != nil else { return }
            _ = world?.scheduler.answer(token, returning: .boolean(started))
        }
        return token
    }

    /// A failed start answers false. A start that worked answers true, or leaves the
    /// wait to `answerLatentQuestWaits` when the call also set a stage.
    func answerStartWaits(of quest: ReferenceKey, started: Bool) {
        var kept: [PapyrusLatentQuestWait] = []
        for var wait in world.latentQuestWaits {
            guard wait.quest == quest, wait.start != nil else {
                kept.append(wait)
                continue
            }
            if started, wait.start == .thenFragments {
                wait.start = nil
                kept.append(wait)
            } else if !world.scheduler.answer(wait.token, returning: .boolean(started)) {
                kept.append(wait)
            }
        }
        world.latentQuestWaits = kept
    }
}
