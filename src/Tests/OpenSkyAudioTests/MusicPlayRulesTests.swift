// The game's music switching, ducking, stopping, looping, and palette rules
// (docs/skyrim/audio/music.md#the-games-music-list).

@testable import OpenSkyAudio
import OpenSkyFormatsESM
import Testing

struct MusicPlayRulesTests {
    @Test func onlyTheLowByteOfThePriorityCounts() {
        #expect(MusicPlayRules.priority(0x0102) == 2)
        #expect(MusicPlayRules.priority(nil) == 50)
    }

    @Test func aStopFadesOverWNAMButAtLeastFourSeconds() {
        #expect(MusicPlayRules.stopFadeSeconds(fadeDuration: nil) == 4)
        #expect(MusicPlayRules.stopFadeSeconds(fadeDuration: 2) == 4)
        #expect(MusicPlayRules.stopFadeSeconds(fadeDuration: 9) == 9)
    }

    /// 6000 hundredths of a dB is -60 dB, a gain of 0.001; the level stops at -100 dB.
    @Test func duckingLowersTheGainByDecibels() {
        #expect(MusicPlayRules.duckedGain(ducking: 0) == 1)
        #expect(abs(MusicPlayRules.duckedGain(ducking: 6000) - 0.001) < 1e-6)
        #expect(MusicPlayRules.duckedGain(ducking: 20000) == MusicPlayRules
            .duckedGain(ducking: 10000))
    }

    @Test func aNoQueueTypeJoinsOnlyWhenItBeatsTheTop() {
        #expect(!MusicPlayRules.admits(priority: 5, doesNotQueue: true, topPriority: 5))
        #expect(MusicPlayRules.admits(priority: 4, doesNotQueue: true, topPriority: 5))
        #expect(MusicPlayRules.admits(priority: 50, doesNotQueue: false, topPriority: 5))
    }

    @Test func theNextCuePointIsTheFirstAfterThePosition() {
        #expect(MusicPlayRules.nextCuePoint(after: 12, cuePoints: [30, 10, 20]) == 20)
        #expect(MusicPlayRules.nextCuePoint(after: 31, cuePoints: [30, 10, 20]) == nil)
    }

    @Test func aLoopJumpsNearItsEndCountTimes() throws {
        var loop = try #require(MusicLoop(begin: 0, end: 10, count: 2))
        let answers = [9.9, 9.96, 9.99, 9.99].map { loop.jumps(at: $0) }
        #expect(answers == [false, true, true, false], "after the last pass the track plays on")
        #expect(MusicLoop(begin: 5, end: 5, count: 1) == nil)
        #expect(MusicLoop(begin: 0, end: 0, count: 1) == nil)
    }

    @Test func aPaletteLayerNeverRepeatsAChildAtOnce() {
        var run = MusicPaletteRun(palette: Self.palette([[1, 2, 3], []]), seed: 7)
        var last: FormID?
        for _ in 0 ..< 20 {
            let pick = run.pick(layer: 0) { _ in true }
            #expect(pick != nil && pick != last)
            last = pick
        }
        #expect(run.pick(layer: 1) { _ in true } == nil, "an empty layer stays silent")
    }

    /// The child that just played stays out, also when no other child passes.
    @Test func aLayerWaitsUntilAnotherChildPasses() {
        var run = MusicPaletteRun(palette: Self.palette([[1, 2]]), seed: 7)
        #expect(run.pick(layer: 0) { $0 == FormID(1) } == FormID(1))
        #expect(run.pick(layer: 0) { $0 == FormID(1) } == nil)
        #expect(run.pick(layer: 0) { $0 == FormID(1) } == nil, "later tries leave it out too")
        #expect(run.pick(layer: 0) { _ in true } == FormID(2))
    }

    @Test func aNewRunLeavesOutTheLastChildOfTheRunBeforeOnce() {
        var run = MusicPaletteRun(palette: Self.palette([[1, 2]]), seed: 7, lastPicks: [0])
        #expect(run.pick(layer: 0) { $0 == FormID(1) } == nil)
        #expect(run.lastPicks == [nil], "the layer started empty, so it forgets the child")
        #expect(run.pick(layer: 0) { $0 == FormID(1) } == FormID(1))
    }

    @Test func aPaletteFadesAtDurationMinusFadeAndEndsAtDuration() {
        #expect(Self.palette([[1]], fadeOut: 90).fadeOutSeconds == 60, "DNAM is cut to FLTV")
        var run = MusicPaletteRun(palette: Self.palette([[1]]), seed: 1)
        #expect(run.advance(by: 54) == .playing)
        #expect(run.advance(by: 1) == .fadeOut(5))
        #expect(run.pick(layer: 0) { _ in true } == nil, "no child starts after the fade")
        #expect(run.advance(by: 4) == .playing)
        #expect(run.advance(by: 1) == .done)
    }

    @Test func aStopRequestFadesOnceOverDNAM() {
        var run = MusicPaletteRun(palette: Self.palette([[1]]), seed: 1)
        #expect(run.requestStop() == 5)
        #expect(run.requestStop() == nil, "a second request changes nothing")
        #expect(run.advance(by: 59) == .playing, "the palette still ends at FLTV")
        #expect(run.advance(by: 1) == .done)
    }

    private static func palette(_ layers: [[UInt32]], fadeOut: Float = 5) -> MusicPalette {
        MusicPalette(
            layers: layers.map { $0.map { FormID($0) } }, duration: 60, fadeOut: fadeOut
        )
    }
}
