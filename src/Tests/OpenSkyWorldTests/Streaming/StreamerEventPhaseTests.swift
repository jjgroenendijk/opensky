// Each streamer event runs its handlers in phase order, whatever order the
// wiring registered them in. The pinned orders are the ones the game relies on.

import OpenSkyGameData
import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct StreamerEventPhaseTests {
    @Test func interactionStepsRunAudioScriptsTheHorseItemsThenAgentEvents() {
        #expect(InteractionStep.allCases == [
            .audio, .scripts, .lastHorse, .worldItems, .agentEvents
        ])
        let schedule = FrameSchedule<InteractionStep, Int>()
        var order: [InteractionStep] = []
        for step in InteractionStep.allCases.reversed() {
            schedule.register(step) { _ in order.append(step) }
        }
        schedule(0)
        #expect(order == InteractionStep.allCases)
    }

    /// The leveled rolls freeze after the reset, and the lock list locks before the scripts
    /// read their references.
    @Test func cellResetPreparesBeforeTheScriptsAttachAndQueuesAfter() {
        #expect(CellAttachStep.allCases == [
            .resetPrepare, .leveledRolls, .bareActors, .lockList, .scripts, .resetEnqueue,
            .audio, .agentEvents
        ])
        #expect(CellDetachStep.allCases == [.scripts, .reset, .hazards, .audio, .agentEvents])
    }

    @Test func theRefusalStepsAndTheTriggerStepsKeepTheirOrder() {
        #expect(ActivationRefusalStep.allCases == [
            .scripts, .lockpicking, .mount, .notice, .agentEvents
        ])
        #expect(TriggerTransitionStep.allCases == [.readout, .scripts])
    }

    @Test func theMountCheckAnswersBeforeTheLockCheck() {
        let gate = ActivationGateSeam()
        gate.register(.lock) { _ in .locked(level: 25, key: nil) }
        gate.register(.mount) { _ in .mounted }
        #expect(gate.refusal(for: Self.target) == .mounted)
    }

    /// `OnActivate` comes before the object's own use, and the lock is part of that use.
    @Test func aBlockedActivationAnswersBeforeTheLock() {
        let gate = ActivationGateSeam()
        gate.register(.ownUse) { _ in .refusedUse }
        gate.register(.lock) { _ in .locked(level: 25, key: nil) }
        #expect(gate.refusal(for: Self.target) == .locked(level: 25, key: nil))
        gate.register(.activation) { _ in .blocked }
        #expect(gate.refusal(for: Self.target) == .blocked)
    }

    @Test func aNilAnswerPassesThePressToTheNextCheck() {
        let gate = ActivationGateSeam()
        gate.register(.lock) { _ in .locked(level: 25, key: nil) }
        gate.register(.mount) { _ in nil }
        #expect(gate.refusal(for: Self.target) == .locked(level: 25, key: nil))
    }

    @Test func withoutChecksEveryPressPasses() {
        #expect(ActivationGateSeam().refusal(for: Self.target) == nil)
    }

    @Test func aCellAttachCarriesTheIntegrationFlagToEveryStep() {
        let streamer = CellStreamerFixture.makeStreamer(runner: ManualCellBuildRunner())
        var seen: [CellAttachStep] = []
        streamer.events.onCellAttached.register(.agentEvents) { _ in seen.append(.agentEvents) }
        streamer.events.onCellAttached.register(.scripts) { attachment in
            #expect(!attachment.isFirstIntegration)
            seen.append(.scripts)
        }
        streamer.events.onCellAttached(CellAttachment(
            scene: CellStreamerFixture.cellScene(),
            isFirstIntegration: false
        ))
        #expect(seen == [.scripts, .agentEvents])
    }

    private static let target = WorldAudioDirectorFixture.makeInteractionEvent(sounds: nil).target
}
