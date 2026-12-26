// FrameSchedule: phase order wins over registration order, and the declared
// world-tick order is pinned.

import Foundation
import OpenSkyFormatsCore
import OpenSkyGameData
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import Synchronization
import Testing

@MainActor
struct FrameScheduleTests {
    @Test func anEmptyScheduleIsANoOp() {
        let schedule = FrameSchedule<WorldTickStep, Float>()
        #expect(schedule.isEmpty)
        schedule(1)
    }

    @Test func stepsRunInPhaseOrderNotRegistrationOrder() {
        let schedule = FrameSchedule<WorldTickStep, Float>()
        var order: [WorldTickStep] = []
        schedule.register(.story) { _ in order.append(.story) }
        schedule.register(.scripts) { _ in order.append(.scripts) }
        schedule.register(.packages) { _ in order.append(.packages) }
        schedule(0.5)
        #expect(order == [.scripts, .packages, .story])
        #expect(schedule.registeredPhases == [.scripts, .packages, .story])
    }

    @Test func aRecordingTimesEachStepByItsPhase() {
        let schedule = FrameSchedule<WorldTickStep, Float>()
        let profiler = FrameProfiler()
        let sink = ScheduleProfileSink()
        schedule.profiler = profiler
        var ran: [WorldTickStep] = []
        schedule.register(.story) { _ in ran.append(.story) }
        schedule.register(.scripts) { _ in ran.append(.scripts) }
        profiler.start(sink)
        profiler.beginFrame(number: 0)
        schedule(0.5)
        profiler.endFrame(gpuMS: nil)
        profiler.stop()
        #expect(ran == [.scripts, .story])
        #expect(sink.stages.map(\.name) == ["scripts", "story"])
    }

    @Test func aSecondStepForOnePhaseIsDropped() {
        let schedule = FrameSchedule<FrameStep, Int>()
        var order: [String] = []
        schedule.register(.hud) { order.append("first:\($0)") }
        schedule.register(.hud) { order.append("second:\($0)") }
        schedule(1)
        #expect(order == ["first:1"])
        #expect(schedule.registeredPhases == [.hud])
    }

    @Test func aLateStepTakesItsOwnSlot() {
        let schedule = FrameSchedule<FrameStep, Int>()
        var order: [String] = []
        schedule.register(.hud) { order.append("hud:\($0)") }
        schedule(1)
        schedule.register(.streaming) { order.append("streaming:\($0)") }
        schedule(2)
        #expect(order == ["hud:1", "streaming:2", "hud:2"])
    }

    /// Moving a case changes the simulation, so a change here must be deliberate.
    @Test func theWorldTickOrderIsPinned() {
        #expect(WorldTickStep.allCases == [
            .survivalMode, .miscStats, .scripts, .actorValues, .magicEffects, .breath, .archery,
            .grab, .ragdoll,
            .combatLoop,
            .enabledActors, .packages, .followerCommands, .perception, .idles,
            .riderDismounts, .dragonFlight,
            .actorGraphs, .vehicles, .farAwayModels, .furniture,
            .objectAnimation, .effectGraphs, .cloth,
            .dialogueCamera, .story
        ])
    }

    @Test func streamingRunsBeforeTheHUDReadsIt() {
        let order = FrameStep.allCases
        let streaming = order.firstIndex(of: .streaming) ?? order.endIndex
        let hud = order.firstIndex(of: .hud) ?? order.startIndex
        #expect(streaming < hud)
        #expect(order.firstIndex(of: .melee) ?? 0 < order.firstIndex(of: .ragdoll) ?? 0)
    }

    @Test func meleeRunsBeforeTheActorStateGraphReadsIt() {
        let order = FrameStep.allCases
        let melee = order.firstIndex(of: .melee) ?? order.endIndex
        let actorState = order.firstIndex(of: .actorState) ?? order.startIndex
        #expect(melee < actorState)
    }
}

private final class ScheduleProfileSink: FrameProfileSink {
    private let batches = Mutex<[FrameProfileBatch]>([])

    func write(_ batch: FrameProfileBatch) {
        batches.withLock { $0.append(batch) }
    }

    func finish() {}

    var stages: [FrameProfileStage] {
        batches.withLock { $0.flatMap(\.stages) }
    }
}
