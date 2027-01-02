// Stage bookkeeping of the world load: states, progress fraction, ordering.

@testable import OpenSkyCells
@testable import OpenSkyLoading
import OpenSkyWorldInterface
import Testing

struct WorldLoadTimelineTests {
    @Test
    func startsWithEveryStagePending() {
        let timeline = WorldLoadTimeline()
        #expect(timeline.finishedCount == 0)
        #expect(timeline.fraction == 0)
        #expect(timeline.runningStages.isEmpty)
        #expect(WorldLoadStage.allCases.allSatisfy { timeline.state(of: $0) == .pending })
    }

    @Test
    func tracksRunningAndFinishedStages() {
        var timeline = WorldLoadTimeline()
        timeline.apply(WorldLoadEvent(stage: .packages, kind: .started))
        timeline.apply(WorldLoadEvent(stage: .dialogue, kind: .started))
        timeline.apply(WorldLoadEvent(stage: .dialogue, kind: .finished(.milliseconds(1400))))

        #expect(timeline.runningStages == [.packages])
        #expect(timeline.state(of: .dialogue) == .finished(.milliseconds(1400)))
        #expect(timeline.finishedCount == 1)
        #expect(timeline.fraction == 1 / Double(WorldLoadStage.allCases.count))
    }

    @Test
    func onlyTheSessionStartStepsRunOnTheMainThread() {
        let main = WorldLoadStage.allCases.filter(\.runsOnMainThread)
        #expect(main == [.renderer, .gameSystems])
        #expect(WorldLoadStage.allCases.last == .gameSystems, "the bar is full at the last step")
    }

    @Test
    func theDataFractionCountsStagesByTheirLastTime() {
        var timeline = WorldLoadTimeline()
        #expect(timeline.dataFraction() == 0)
        timeline.apply(WorldLoadEvent(stage: .items, kind: .finished(.seconds(3))))
        #expect(timeline.seconds == [.items: 3])
        let others = Double(WorldLoadStage.allCases.count - 3)
        #expect(abs(timeline.dataFraction() - 1 / (others + 1)) < 1e-9)
        // The average of 3 and 1 stands in for each stage without a time.
        let weighed = timeline.dataFraction(weighing: [.items: 3, .quests: 1])
        #expect(abs(weighed - 3 / (4 + 2 * (others - 1))) < 1e-9)
        for stage in WorldLoadStage.allCases where !stage.runsOnMainThread {
            timeline.apply(WorldLoadEvent(stage: stage, kind: .finished(.seconds(1))))
        }
        #expect(timeline.dataFraction() == 1, "the game opens after these stages")
    }

    @Test
    func listsFinishedStagesSlowestFirst() {
        var timeline = WorldLoadTimeline()
        timeline.apply(WorldLoadEvent(stage: .settings, kind: .finished(.milliseconds(70))))
        timeline.apply(WorldLoadEvent(stage: .items, kind: .finished(.milliseconds(4500))))
        timeline.apply(WorldLoadEvent(stage: .quests, kind: .finished(.milliseconds(1500))))

        #expect(timeline.slowestFirst.map(\.stage) == [.items, .quests, .settings])
    }

    @Test
    func formatsSecondsWithTwoDecimals() {
        #expect(Duration.milliseconds(1250).secondsText == "1.25 s")
        #expect(Duration.zero.secondsText == "0.00 s")
    }
}
