// The game's simulation frame time: whole milliseconds of a millisecond counter, the
// 1/6 s cap, and the mean without the largest and smallest of the last frames.

import Foundation
@testable import OpenSkyGameData
@testable import OpenSkyRenderCore
import Testing

struct FrameTimeSmoothingTests {
    @Test
    func wholeMillisecondsCanBeZeroAndAddUp() {
        #expect(FrameTimeSmoothing.wholeMilliseconds(from: 1.0004, to: 1.0009) == 0)
        // Steps of 1/60 s read 16 or 17 ms, and 60 of them add up to one second.
        var total: Float = 0
        for frame in 0 ..< 60 {
            let time = FrameTimeSmoothing.wholeMilliseconds(
                from: 10 + Double(frame) / 60, to: 10 + Double(frame + 1) / 60
            )
            #expect(time == 0.016 || time == 0.017)
            total += time
        }
        #expect(abs(total - 1) < 0.0015)
    }

    @Test
    func steadyFrameRateKeepsItsTime() {
        var smoothing = FrameTimeSmoothing()
        var last: Float = 0
        for _ in 0 ..< 20 {
            last = smoothing.smooth(0.02)
        }
        #expect(abs(last - 0.02) < 1e-6)
    }

    @Test
    func aNewHistoryStartsAtTheStartingTime() {
        var smoothing = FrameTimeSmoothing()
        // Seven slots of 0.016 s and one of 0.02 s, without 0.02 and one 0.016, over 6.
        let first = smoothing.smooth(0.02)
        #expect(abs(first - 0.016) < 1e-6)
    }

    @Test
    func oneLongFrameIsSpreadOverTheNextFrames() {
        var smoothing = FrameTimeSmoothing()
        for _ in 0 ..< 8 {
            _ = smoothing.smooth(0.02)
        }
        // A 0.15 s frame: 0.05 s of it is left out, the smallest 0.02 too, over 6.
        let long = smoothing.smooth(0.15)
        #expect(abs(long - (0.02 * 7 + 0.15 - 0.05 - 0.02) / 6) < 1e-6)
        let next = smoothing.smooth(0.02)
        #expect(abs(next - long) < 1e-6)
        for _ in 0 ..< 7 {
            _ = smoothing.smooth(0.02)
        }
        let settled = smoothing.smooth(0.02)
        #expect(abs(settled - 0.02) < 1e-6)
    }

    @Test
    func offOrShortHistoryKeepsTheCutTime() {
        var off = FrameTimeSmoothing(compensates: false)
        var short = FrameTimeSmoothing(historySize: 2)
        var long = FrameTimeSmoothing(historySize: 255)
        for _ in 0 ..< 10 {
            _ = off.smooth(0.02)
            _ = short.smooth(0.02)
            _ = long.smooth(0.02)
        }
        let offTime = off.smooth(0.15)
        #expect(offTime == 0.15)
        let shortTime = short.smooth(0.15)
        #expect(shortTime == 0.15)
        let longTime = long.smooth(0.15)
        #expect(longTime == 0.15)
    }

    @Test
    func clockCutsCapsAndSmooths() {
        var clock = FrameSimClock(
            maxDelta: FrameSimClock.simulationFrameCap,
            smoothing: FrameTimeSmoothing(compensates: false)
        )
        _ = clock.advance(to: 100, paused: false)
        let cut = clock.advance(to: 100.0207, paused: false)
        #expect(cut == 0.020)
        let capped = clock.advance(to: 101, paused: false)
        #expect(capped == FrameSimClock.simulationFrameCap)
    }

    @Test
    func aPausedFrameStillFeedsTheHistory() {
        var clock = FrameSimClock(
            maxDelta: FrameSimClock.simulationFrameCap, smoothing: FrameTimeSmoothing()
        )
        _ = clock.advance(to: 100, paused: false)
        let paused = clock.advance(to: 100.125, paused: true)
        #expect(paused == 0)
        // Slots: six of 0.016 s, the paused 0.125 s, and 0.015 s.
        let time = clock.advance(to: 100.140625, paused: false)
        #expect(abs(time - (0.016 * 6 + 0.125 + 0.015 - 0.05 - 0.015) / 6) < 1e-5)
    }

    @Test
    func settingsComeFromTheDisplaySection() {
        let ini = INISettings(sources: [INISettingsSource(
            name: "Skyrim.ini",
            file: INIFile(data: Data(
                "[Display]\nbCompensateUnstableFrameTime=0\niUnstableFrameTimeHistorySize=5\n".utf8
            ))
        )])
        let smoothing = FrameTimeSmoothing(ini: ini)
        #expect(!smoothing.compensates)
        #expect(smoothing.historySize == 5)
        #expect(FrameTimeSmoothing(ini: INISettings(sources: [])) == FrameTimeSmoothing())
    }
}
