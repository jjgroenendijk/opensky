// The `Quest` native family. The receiver resolves to the QUST record's
// `ReferenceKey`, and each native is one `PapyrusWorldBridge` call; `QuestRuntime`
// owns the stage and objective rules. Both the native and the `Quest.psc`
// wrapper names are registered, because either can arrive.
//
// Documented in docs/skyrim/scripting/papyrus-quests.md, with the natives left out on purpose.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.QuestNatives {
    public static func installQuest(into registry: inout PapyrusNativeRegistry) {
        installQuestReads(into: &registry)
        installQuestRunState(into: &registry)
        installQuestStages(into: &registry)
        installQuestObjectives(into: &registry)
        installQuestObjectiveReads(into: &registry)
        // `bool UpdateCurrentInstanceGlobal(GlobalVariable)` refreshes the quest's own
        // copy of a text global (docs/skyrim/ui/journal.md#text-replacement).
        registerMutation(&registry, ["UpdateCurrentInstanceGlobal"]) { call, world, key in
            guard let global = objectArgument(call, at: 0).flatMap(world.referenceKey(for:))
            else { return failure(call, "UpdateCurrentInstanceGlobal needs a global") }
            let hadCopy = try world.roles.quests.updateInstanceGlobal(global, for: key)
            return .returned(.boolean(hadCopy))
        }
    }

    /// `bool IsRunning()`, `bool IsCompleted()`, `int GetCurrentStageID()` and
    /// `bool IsStageDone(int aiStage)`, with their wrapper spellings. Each is
    /// answered by `QuestRuntimeState`
    /// (<https://ck.uesp.net/wiki/GetCurrentStageID_-_Quest>).
    private static func installQuestReads(into registry: inout PapyrusNativeRegistry) {
        register(&registry, ["IsRunning"]) { _, state in
            .returned(.boolean(state.reportsRunning))
        }
        register(&registry, ["IsStarting"]) { _, state in
            .returned(.boolean(state.isStarting))
        }
        register(&registry, ["IsCompleted"]) { _, state in
            .returned(.boolean(state.isCompleted))
        }
        // A stop finishes at once in OpenSky, so there is no stopping phase to report.
        register(&registry, ["IsStopped"]) { _, state in
            .returned(.boolean(state.reportsStopped))
        }
        register(&registry, ["GetCurrentStageID", "GetStage"]) { _, state in
            .returned(.integer(Int32(state.stageValue)))
        }
        register(&registry, ["IsStageDone", "GetStageDone"]) { call, state in
            guard let stage = stageArgument(call, at: 0) else {
                return failure(call, "\(call.functionName) needs a stage index")
            }
            return .returned(.boolean(state.isStageDone(stage)))
        }
    }

    /// `bool Start()`, `Stop()` and `CompleteQuest()`
    /// (<https://ck.uesp.net/wiki/Start_-_Quest>). Only `Start` returns a value.
    private static func installQuestRunState(into registry: inout PapyrusNativeRegistry) {
        registerMutation(&registry, ["Start"]) { call, world, key in
            try queuedStart(call, world, key) ??
                .returned(.boolean(true))
        }
        registerMutation(&registry, ["Stop"]) { _, world, key in
            try world.roles.quests.stopQuest(for: key)
            return .returned(.none)
        }
        registerMutation(&registry, ["CompleteQuest"]) { _, world, key in
            try world.roles.quests.completeQuest(for: key)
            return .returned(.none)
        }
    }

    /// `bool SetCurrentStageID(int aiStage)` and its `SetStage` wrapper
    /// (<https://ck.uesp.net/wiki/SetStage_-_Quest>). An unknown stage is a native
    /// failure, so the script gets the documented false and the tally records it.
    private static func installQuestStages(into registry: inout PapyrusNativeRegistry) {
        registerMutation(&registry, ["SetCurrentStageID", "SetStage"]) { call, world, key in
            guard let stage = stageArgument(call, at: 0) else {
                return failure(call, "\(call.functionName) needs a stage index")
            }
            if let waiting = try queuedStart(call, world, key, marks: (stage, nil)) {
                return waiting
            }
            let set = try world.roles.quests.setQuestStage(stage, for: key)
            return latent(.boolean(set), quest: key, world: world)
        }
    }

    /// Asks for the start of a quest that does not run. Nil: the quest runs, so the
    /// caller goes on. Else the result of the call: a wait, or the answer at once.
    private static func queuedStart(
        _ call: PapyrusNativeCall, _ world: any PapyrusWorldBridge, _ key: ReferenceKey,
        marks: (stage: UInt16?, objective: UInt16?) = (nil, nil)
    ) throws -> PapyrusNativeResult? {
        let (stage, objective) = marks
        guard !isRunning(key, in: world) else { return nil }
        switch try world.roles.quests.requestQuestStart(
            for: key, stage: stage, objective: objective
        ) {
        case .answered(true):
            return nil
        case .answered(false):
            return .returned(objective == nil ? .boolean(false) : .none)
        case let .refused(reason):
            return failure(call, reason)
        case .queued:
            guard objective == nil, let runtime = (world as? PapyrusWorldStateBridge)?.world else {
                return .returned(objective == nil ? .boolean(true) : .none)
            }
            return runtime.questRuns.awaitQuestStart(of: key, thenFragments: stage != nil)
        }
    }

    private static func isRunning(_ key: ReferenceKey, in world: any PapyrusWorldBridge) -> Bool {
        attempt { try world.roles.quests.questState(for: key).isRunning } ?? false
    }

    /// The answer once the fragments the call queued have run.
    private static func latent(
        _ value: PapyrusValue, quest: ReferenceKey, world: any PapyrusWorldBridge
    ) -> PapyrusNativeResult {
        guard let runtime = (world as? PapyrusWorldStateBridge)?.world else {
            return .returned(value)
        }
        return runtime.questRuns.awaitQuestFragments(of: quest, answering: value)
    }

    /// `SetObjectiveDisplayed(int aiObjective, bool abDisplayed = true, bool
    /// abForce = false)` and the completed and failed setters, each changing only
    /// its own flag. `abForce` only re-announces in the journal UI, so it is ignored.
    private static func installQuestObjectives(into registry: inout PapyrusNativeRegistry) {
        registerMutation(&registry, ["SetObjectiveDisplayed"]) { call, world, key in
            guard let objective = stageArgument(call, at: 0) else {
                return failure(call, "\(call.functionName) needs an objective index")
            }
            let displayed = flag(call, at: 1)
            // Showing an objective of a stopped quest queues its start; the objective
            // shows once the quest runs.
            if
                displayed,
                let answer = try queuedStart(call, world, key, marks: (nil, objective))
            {
                return answer
            }
            try world.roles.quests.setQuestObjectiveDisplayed(objective, displayed, for: key)
            return .returned(.none)
        }
        registerMutation(&registry, ["SetObjectiveCompleted"]) { call, world, key in
            guard let objective = stageArgument(call, at: 0) else {
                return failure(call, "\(call.functionName) needs an objective index")
            }
            try world.roles.quests.setQuestObjectiveCompleted(
                objective,
                flag(call, at: 1),
                for: key
            )
            return .returned(.none)
        }
        registerMutation(&registry, ["SetObjectiveFailed"]) { call, world, key in
            guard let objective = stageArgument(call, at: 0) else {
                return failure(call, "\(call.functionName) needs an objective index")
            }
            try world.roles.quests.setQuestObjectiveFailed(objective, flag(call, at: 1), for: key)
            return .returned(.none)
        }
        // Completes the objectives the quest has shown; one never shown has no journal row.
        registerMutation(&registry, ["CompleteAllObjectives"]) { _, world, key in
            for objective in try world.roles.quests.questState(for: key).objectives.map(\.index) {
                try world.roles.quests.setQuestObjectiveCompleted(objective, true, for: key)
            }
            return .returned(.none)
        }
        // "Any objectives completed will be flagged as failed in the journal"
        // (<https://ck.uesp.net/wiki/FailAllObjectives_-_Quest>).
        registerMutation(&registry, ["FailAllObjectives"]) { _, world, key in
            try world.roles.quests.failAllQuestObjectives(for: key)
            return .returned(.none)
        }
    }

    /// `bool IsObjectiveDisplayed(int)`, `IsObjectiveCompleted(int)`, and
    /// `IsObjectiveFailed(int)`. An objective nothing touched reads all false.
    private static func installQuestObjectiveReads(into registry: inout PapyrusNativeRegistry) {
        let reads: [(String, @Sendable (QuestObjectiveState) -> Bool)] = [
            ("IsObjectiveDisplayed", \.isDisplayed),
            ("IsObjectiveCompleted", \.isCompleted),
            ("IsObjectiveFailed", \.isFailed)
        ]
        for (name, flag) in reads {
            register(&registry, [name]) { call, state in
                guard let objective = stageArgument(call, at: 0) else {
                    return failure(call, "\(name) needs an objective index")
                }
                return .returned(.boolean(flag(state.objective(objective))))
            }
        }
    }

    /// Registers a read that only needs the receiver's quest state, under
    /// every spelling `names` gives.
    private static func register(
        _ registry: inout PapyrusNativeRegistry,
        _ names: [String],
        _ body: @escaping @MainActor @Sendable (
            PapyrusNativeCall, QuestRuntimeState
        ) -> PapyrusNativeResult
    ) {
        registerMutation(&registry, names) { call, world, key in
            try body(call, world.roles.quests.questState(for: key))
        }
    }

    /// Registers a quest native under every spelling `names` gives, funnelling
    /// the two shared failures — no world receiver, and a thrown quest error —
    /// through one place so no quest native can report one of them differently.
    private static func registerMutation(
        _ registry: inout PapyrusNativeRegistry,
        _ names: [String],
        _ body: @escaping @MainActor @Sendable (
            PapyrusNativeCall, any PapyrusWorldBridge, ReferenceKey
        ) throws -> PapyrusNativeResult
    ) {
        for name in names {
            registry.register(PapyrusNativeFunction(
                scriptName: "Quest",
                functionName: name
            ) { call, context in
                guard let target = worldTarget(call, context) else {
                    return needsWorld(call)
                }
                do {
                    return try body(call, target.world, target.key)
                } catch {
                    return failure(
                        call,
                        "\(call.functionName) refused: \(String(describing: error))"
                    )
                }
            })
        }
    }

    /// A stage or objective index argument. Both are `int` in Papyrus and
    /// `UInt16` on disk, so a negative or out-of-range number names no stage
    /// the record can declare and is refused rather than wrapped.
    private static func stageArgument(_ call: PapyrusNativeCall, at index: Int) -> UInt16? {
        guard let raw = integer(call, at: index) else { return nil }
        return UInt16(exactly: raw)
    }

    /// An optional Bool argument, defaulting to true — which is the default
    /// every one of the three objective setters declares.
    private static func flag(_ call: PapyrusNativeCall, at index: Int) -> Bool {
        guard call.arguments.indices.contains(index) else { return true }
        return switch call.arguments[index] {
        case let .boolean(value): value
        case let .integer(value): value != 0
        default: true
        }
    }
}
