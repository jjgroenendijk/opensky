// When the art of an old weather goes
// (docs/skyrim/sky/weather-events.md#how-the-effect-stops).

@testable import OpenSkyEffects
import Testing

struct WeatherEffectStopTests {
    /// One frame of the effect: its length and the graph's status.
    private typealias Frame = (seconds: Float, graph: EffectGraphStatus)

    /// Whether the art goes in each frame, and how often the stop event was sent.
    private static func run(
        _ frames: [Frame], isTaken: Bool = true
    ) -> (ends: [Bool], raised: Int) {
        var stop = WeatherEffectStop()
        var raised = 0
        let ends = frames.map { frame in
            stop.ends(after: frame.seconds, graph: frame.graph) {
                raised += 1
                return isTaken
            }
        }
        return (ends, raised)
    }

    @Test func artWithoutAGraphGoesAtOnce() {
        let result = Self.run([(0, .noGraph)])
        #expect(result.ends == [true])
        #expect(result.raised == 0)
    }

    @Test func aGraphThatDoesNotTakeTheEventLosesItsArtAtOnce() {
        #expect(Self.run([(0, .running(ended: false))], isTaken: false).ends == [true])
    }

    @Test func theWaitEndsAfterMoreThanThreeSeconds() {
        let running = EffectGraphStatus.running(ended: false)
        let result = Self.run([(0, running), (1.5, running), (1.5, running), (0.1, running)])
        #expect(result.ends == [false, false, false, true])
        #expect(result.raised == 1)
    }

    @Test func theEndEventEndsTheWaitEarly() {
        let result = Self.run([
            (0, .running(ended: false)), (0.5, .running(ended: false)), (0.5, .running(ended: true))
        ])
        #expect(result.ends == [false, false, true])
    }

    @Test func anEarlierEndEventCountsWhenTheStopIsSent() {
        let result = Self.run([(0, .running(ended: true))])
        #expect(result.ends == [true])
        #expect(result.raised == 1)
    }

    /// The 3 s start when the graph is there, not at the stop.
    @Test func theStopWaitsForAGraphThatLoads() {
        let running = EffectGraphStatus.running(ended: false)
        let result = Self.run([(0, .loading), (10, .loading), (1, running), (2.5, running)])
        #expect(result.ends == [false, false, false, false])
        #expect(result.raised == 1)
    }
}
