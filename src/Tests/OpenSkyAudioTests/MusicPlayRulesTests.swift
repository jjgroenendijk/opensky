// The game's music switching, ducking, stopping, looping, and palette rules
// (docs/skyrim/audio/music.md#the-games-music-list).

@testable import OpenSkyAudio
import Testing

struct MusicPlayRulesTests {
    @Test func onlyTheLowByteOfThePriorityCounts() {
        #expect(MusicPlayRules.priority(0x0102) == 2)
        #expect(MusicPlayRules.priority(nil) == 100)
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
        let children = ["a", "b", "c"].map { PlayableMusicTrack(editorID: $0, path: $0) }
        let palette = MusicPalette(layers: [children, []], duration: 60, fadeOut: 5)
        var run = MusicPaletteRun(palette: palette, seed: 7)
        var last: String?
        for _ in 0 ..< 20 {
            let pick = run.pick(layer: 0)?.path
            #expect(pick != nil && pick != last)
            last = pick
        }
        #expect(run.pick(layer: 1) == nil, "an empty layer stays silent")
    }

    @Test func aPaletteFadesAtDurationMinusFadeAndEndsAtDuration() {
        let palette = MusicPalette(
            layers: [[PlayableMusicTrack(editorID: "a", path: "a")]], duration: 60, fadeOut: 90
        )
        #expect(palette.fadeOutSeconds == 60, "DNAM is cut down to FLTV")
        var run = MusicPaletteRun(
            palette: MusicPalette(layers: palette.layers, duration: 60, fadeOut: 5), seed: 1
        )
        #expect(run.advance(by: 54) == .playing)
        #expect(run.advance(by: 1) == .fadeOut(5))
        #expect(run.pick(layer: 0) == nil, "no child starts after the fade")
        #expect(run.advance(by: 4) == .playing)
        #expect(run.advance(by: 1) == .done)
    }

    @Test func aStopRequestFadesOnceOverDNAM() {
        let palette = MusicPalette(
            layers: [[PlayableMusicTrack(editorID: "a", path: "a")]], duration: 60, fadeOut: 5
        )
        var run = MusicPaletteRun(palette: palette, seed: 1)
        #expect(run.requestStop() == 5)
        #expect(run.requestStop() == nil, "a second request changes nothing")
        #expect(run.advance(by: 59) == .playing, "the palette still ends at FLTV")
        #expect(run.advance(by: 1) == .done)
    }
}
