// The `Quest` native family, invoked directly against a synthetic
// quest: one test per registered function plus its failure path.
//
// Fixtures are synthetic — never extracted game files (AGENTS.md "Legal & IP
// boundary").

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusNativeQuestTests {
    private struct Fixture {
        let session: PapyrusWorldFixture.Session
        let registry: PapyrusNativeRegistry
        let handle: PapyrusObjectHandle
    }

    private func fixture(startGameEnabled: Bool = true) throws -> Fixture {
        let session = try PapyrusQuestFixture.session(
            quest: PapyrusQuestFixture.quest(startGameEnabled: startGameEnabled)
        )
        PapyrusWorldFixture.drain(session.world)
        return Fixture(
            session: session,
            registry: PapyrusWorldFixture.registry(for: session),
            handle: session.world.objectHandle(for: PapyrusQuestFixture.questKey)
        )
    }

    @discardableResult
    private func call(
        _ functionName: String,
        _ fixture: Fixture,
        receiver: PapyrusObjectHandle?,
        arguments: [PapyrusValue] = [],
        returnType: PapyrusType = .none
    ) -> PapyrusNativeResult {
        fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "Quest", functionName, receiver: receiver,
            arguments: arguments, returnType: returnType
        ))
    }

    /// A queued start fills its aliases on one step and runs on the next.
    private func runQueuedStart(_ fixture: Fixture) {
        fixture.session.world.scriptEvents.stepFixed()
        PapyrusWorldFixture.drain(fixture.session.world)
    }

    private func isSuspended(_ result: PapyrusNativeResult) -> Bool {
        if case .suspended = result {
            return true
        }
        return false
    }

    /// A handle no quest is behind: the natives fail with a reason rather than
    /// answering for a quest this session does not define.
    private func strangerHandle(_ fixture: Fixture) -> PapyrusObjectHandle {
        fixture.session.world.objectHandle(
            for: .plugin(name: PapyrusWorldFixture.pluginName, objectID: 0x0000_0DED)
        )
    }

    @Test func isRunningAndIsCompletedReadTheSessionState() throws {
        let fixture = try fixture()
        #expect(call(
            "IsRunning", fixture, receiver: fixture.handle, returnType: .boolean
        ) == .returned(.boolean(true)))
        #expect(call(
            "IsCompleted", fixture, receiver: fixture.handle, returnType: .boolean
        ) == .returned(.boolean(false)))

        #expect(call(
            "CompleteQuest", fixture, receiver: fixture.handle
        ) == .returned(.none))
        #expect(call(
            "IsCompleted", fixture, receiver: fixture.handle, returnType: .boolean
        ) == .returned(.boolean(true)))
        // `CompleteQuest` flags completion and nothing else: the quest is still
        // running afterwards.
        #expect(call(
            "IsRunning", fixture, receiver: fixture.handle, returnType: .boolean
        ) == .returned(.boolean(true)))
    }

    /// `GetCurrentStageID` reports the highest stage reached, and both
    /// spellings of it answer the same. A quest that has reached nothing
    /// reports 0.
    @Test func getStageReportsTheHighestStageReached() throws {
        let fixture = try fixture()
        #expect(call(
            "GetStage", fixture, receiver: fixture.handle, returnType: .integer
        ) == .returned(.integer(0)))

        #expect(call(
            "SetStage", fixture, receiver: fixture.handle,
            arguments: [.integer(20)], returnType: .boolean
        ) == .returned(.boolean(true)))
        // The stage queues a fragment, so the latent call waits for it to run.
        let fragmentSet = call(
            "SetStage", fixture, receiver: fixture.handle,
            arguments: [.integer(Int32(PapyrusQuestFixture.fragmentStage))],
            returnType: .boolean
        )
        let waits = if case .suspended = fragmentSet {
            true
        } else {
            false
        }
        #expect(waits)

        for name in ["GetStage", "GetCurrentStageID"] {
            #expect(call(
                name, fixture, receiver: fixture.handle, returnType: .integer
            ) == .returned(.integer(20)))
        }
    }

    /// A stage is done only when it was explicitly visited: reaching 20 does
    /// not make 10 done.
    @Test func getStageDoneOnlyReportsVisitedStages() throws {
        let fixture = try fixture()
        call("SetStage", fixture, receiver: fixture.handle, arguments: [.integer(20)])

        for name in ["GetStageDone", "IsStageDone"] {
            #expect(call(
                name, fixture, receiver: fixture.handle,
                arguments: [.integer(20)], returnType: .boolean
            ) == .returned(.boolean(true)))
            #expect(call(
                name, fixture, receiver: fixture.handle,
                arguments: [.integer(Int32(PapyrusQuestFixture.fragmentStage))],
                returnType: .boolean
            ) == .returned(.boolean(false)))
        }
    }

    /// A stage the quest does not declare leaves the state alone and reports
    /// the documented false, while the tally still records the failure.
    @Test func setStageRefusesAStageTheQuestDoesNotDeclare() throws {
        let fixture = try fixture()
        let result = call(
            "SetStage", fixture, receiver: fixture.handle,
            arguments: [.integer(999)], returnType: .boolean
        )
        #expect(PapyrusWorldFixture.isInvalidArguments(result))
        #expect(try PapyrusQuestFixture.state(fixture.session).stagesReached.isEmpty)
    }

    /// A negative stage names nothing a QUST can declare and is refused before
    /// it reaches the quest layer.
    @Test func setStageRefusesANegativeStage() throws {
        let fixture = try fixture()
        #expect(PapyrusWorldFixture.isInvalidArguments(call(
            "SetStage", fixture, receiver: fixture.handle,
            arguments: [.integer(-1)], returnType: .boolean
        )))
        #expect(PapyrusWorldFixture.isInvalidArguments(call(
            "SetStage", fixture, receiver: fixture.handle, returnType: .boolean
        )))
    }
}

extension PapyrusNativeQuestTests {
    /// `Start` and `Stop` move the running flag and the script instances with
    /// it. Stopping keeps the stages the quest reached.
    @Test func aGlobalOffTheLoadOrderRefreshesNoCopy() throws {
        let fixture = try fixture(startGameEnabled: true)
        let stranger = ReferenceKey.plugin(name: "NoSuchPlugin.esp", objectID: 0x800)
        #expect(try !fixture.session.bridge.questScripts.updateInstanceGlobal(
            stranger, for: PapyrusQuestFixture.questKey
        ))
    }

    @Test func startAndStopMoveTheRunningFlag() throws {
        let fixture = try fixture(startGameEnabled: false)
        #expect(call(
            "IsRunning", fixture, receiver: fixture.handle, returnType: .boolean
        ) == .returned(.boolean(false)))

        // The start is queued, and the calling script waits for it.
        let start = call("Start", fixture, receiver: fixture.handle, returnType: .boolean)
        #expect(isSuspended(start))
        runQueuedStart(fixture)
        #expect(call(
            "IsRunning", fixture, receiver: fixture.handle, returnType: .boolean
        ) == .returned(.boolean(true)))
        #expect(fixture.session.world.questInstanceKeys.count == 2)
        call(
            "SetStage", fixture, receiver: fixture.handle,
            arguments: [.integer(20)], returnType: .boolean
        )

        #expect(call("Stop", fixture, receiver: fixture.handle) == .returned(.none))
        #expect(call(
            "IsRunning", fixture, receiver: fixture.handle, returnType: .boolean
        ) == .returned(.boolean(false)))
        PapyrusWorldFixture.drain(fixture.session.world)
        // The stop runs the shut-down stage, and the scripts stay.
        #expect(fixture.session.world.questInstanceKeys.count == 2)
        #expect(try PapyrusQuestFixture.state(fixture.session).stagesReached
            == [PapyrusQuestFixture.startUpStage, 20, PapyrusQuestFixture.shutDownStage])
    }

    /// Setting any stage starts a stopped quest and attaches its scripts.
    @Test func setStageStartsAStoppedQuest() throws {
        let fixture = try fixture(startGameEnabled: false)
        let set = call(
            "SetStage", fixture, receiver: fixture.handle,
            arguments: [.integer(20)], returnType: .boolean
        )
        #expect(isSuspended(set))
        runQueuedStart(fixture)
        let state = try PapyrusQuestFixture.state(fixture.session)
        #expect(state.isRunning)
        #expect(state.isStageDone(20))
        #expect(fixture.session.world.questInstanceKeys.count == 2)
    }

    /// `Start` returns with the quest at its start-up stage.
    @Test func startSetsTheStartUpStage() throws {
        let fixture = try fixture(startGameEnabled: false)
        call("Start", fixture, receiver: fixture.handle, returnType: .boolean)
        runQueuedStart(fixture)
        let state = try PapyrusQuestFixture.state(fixture.session)
        #expect(state.isStageDone(PapyrusQuestFixture.startUpStage))
    }

    /// The three objective setters are independent, each defaulting to true,
    /// and each refusing an objective the quest does not declare.
    @Test func objectiveSettersAreIndependent() throws {
        let fixture = try fixture()
        let index = Int32(PapyrusQuestFixture.objectiveIndex)
        call(
            "SetObjectiveDisplayed",
            fixture,
            receiver: fixture.handle,
            arguments: [.integer(index)]
        )
        call(
            "SetObjectiveCompleted",
            fixture,
            receiver: fixture.handle,
            arguments: [.integer(index), .boolean(true)]
        )

        let objective = try PapyrusQuestFixture.state(fixture.session)
            .objective(PapyrusQuestFixture.objectiveIndex)
        #expect(objective.isDisplayed)
        #expect(objective.isCompleted)
        #expect(!objective.isFailed)

        call(
            "SetObjectiveCompleted", fixture, receiver: fixture.handle,
            arguments: [.integer(index), .boolean(false)]
        )
        call("CompleteAllObjectives", fixture, receiver: fixture.handle, arguments: [])
        #expect(try PapyrusQuestFixture.state(fixture.session)
            .objective(PapyrusQuestFixture.objectiveIndex).isCompleted)

        #expect(PapyrusWorldFixture.isInvalidArguments(call(
            "SetObjectiveFailed", fixture, receiver: fixture.handle,
            arguments: [.integer(77)]
        )))
    }

    /// The objective reads answer each flag on its own, and `FailAllObjectives`
    /// fails a shown objective that is not completed.
    @Test func objectiveReadsAndFailAll() throws {
        let fixture = try fixture()
        let index: [PapyrusValue] = [.integer(Int32(PapyrusQuestFixture.objectiveIndex))]
        func read(_ name: String) -> PapyrusNativeResult {
            call(name, fixture, receiver: fixture.handle, arguments: index, returnType: .boolean)
        }
        #expect(read("IsObjectiveDisplayed") == .returned(.boolean(false)))
        call("SetObjectiveDisplayed", fixture, receiver: fixture.handle, arguments: index)
        #expect(read("IsObjectiveDisplayed") == .returned(.boolean(true)))
        #expect(read("IsObjectiveCompleted") == .returned(.boolean(false)))

        call("FailAllObjectives", fixture, receiver: fixture.handle)
        #expect(read("IsObjectiveFailed") == .returned(.boolean(true)))
        #expect(read("IsObjectiveCompleted") == .returned(.boolean(false)))
    }

    /// `FailAllObjectives` crosses out a completed objective too.
    @Test func failAllObjectivesFailsACompletedOne() throws {
        let fixture = try fixture()
        let index: [PapyrusValue] = [.integer(Int32(PapyrusQuestFixture.objectiveIndex))]
        call("SetObjectiveCompleted", fixture, receiver: fixture.handle, arguments: index)
        call("FailAllObjectives", fixture, receiver: fixture.handle)
        #expect(call(
            "IsObjectiveFailed", fixture, receiver: fixture.handle, arguments: index,
            returnType: .boolean
        ) == .returned(.boolean(true)))
    }

    @Test func isStoppedIsTheOppositeOfRunning() throws {
        let fixture = try fixture()
        #expect(call("IsStopped", fixture, receiver: fixture.handle, returnType: .boolean)
            == .returned(.boolean(false)))
        call("Stop", fixture, receiver: fixture.handle)
        #expect(call("IsStopped", fixture, receiver: fixture.handle, returnType: .boolean)
            == .returned(.boolean(true)))
    }

    /// Every quest native refuses a handle no quest in this session is behind,
    /// rather than answering for a quest that does not exist.
    @Test func everyNativeRefusesAnUnknownQuestHandle() throws {
        let fixture = try fixture()
        let stranger = strangerHandle(fixture)
        let calls: [(String, [PapyrusValue])] = [
            ("IsRunning", []), ("IsCompleted", []), ("GetStage", []),
            ("GetCurrentStageID", []), ("GetStageDone", [.integer(10)]),
            ("IsStageDone", [.integer(10)]), ("Start", []), ("Stop", []),
            ("CompleteQuest", []), ("SetStage", [.integer(10)]),
            ("SetCurrentStageID", [.integer(10)]),
            ("SetObjectiveDisplayed", [.integer(10)]),
            ("SetObjectiveCompleted", [.integer(10)]),
            ("SetObjectiveFailed", [.integer(10)]), ("CompleteAllObjectives", [])
        ]
        for (name, arguments) in calls {
            #expect(
                PapyrusWorldFixture.isInvalidArguments(call(
                    name, fixture, receiver: stranger, arguments: arguments
                )),
                "\(name) answered for an unknown quest"
            )
            #expect(
                PapyrusWorldFixture.isInvalidArguments(call(
                    name, fixture, receiver: nil, arguments: arguments
                )),
                "\(name) answered with no receiver"
            )
        }
    }

    /// A session with no quest index at all — a synthetic scene — fails every
    /// quest native with the seam's own error rather than inventing state.
    @Test func aSessionWithoutQuestDataFailsHonestly() throws {
        let fixture = try fixture()
        fixture.session.bridge.questRuntime = nil
        #expect(PapyrusWorldFixture.isInvalidArguments(call(
            "IsRunning", fixture, receiver: fixture.handle, returnType: .boolean
        )))
    }

    /// A skipped opening quest ends at once: no shut-down stage, and no fragment that waits.
    @Test func aDroppedQuestLosesItsQueuedFragments() throws {
        let fixture = try fixture()
        let (world, bridge) = (fixture.session.world, fixture.session.bridge)
        call(
            "SetStage", fixture, receiver: fixture.handle,
            arguments: [.integer(Int32(PapyrusQuestFixture.fragmentStage))]
        )
        #expect(world.eventQueue.contains { $0.target.reference == PapyrusQuestFixture.questKey })
        try bridge.dropQuest(for: PapyrusQuestFixture.questKey)
        #expect(world.eventQueue.isEmpty)
        let state = try #require(bridge.questRuntime).state(of: PapyrusQuestFixture.questFormID)
        #expect(!state.isRunning)
        #expect(state.currentStage == PapyrusQuestFixture.fragmentStage)
    }
}
