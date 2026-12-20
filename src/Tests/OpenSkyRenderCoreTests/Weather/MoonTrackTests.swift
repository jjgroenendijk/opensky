// One moon's running angle and its phase swap (docs/skyrim/sky/celestial-sky.md#moons).

@testable import OpenSkyRenderCore
import Testing

struct MoonTrackTests {
    private let secunda = SkySettings.vanilla.secunda

    @Test func aNewMoonStandsAtTheTopPlusTheHoursOfTheDay() {
        var track = MoonTrack()
        #expect(track.pathDegrees == 90)
        track.advance(hour: 20, speed: 0.3)
        // 0.3 * 60 * 20 + 90 = 450, one full turn past the top.
        #expect(abs(track.pathDegrees - 90) < 1e-3)
    }

    /// The reference game moved Secunda by 36 degrees every 2 hours.
    @Test func theAngleGrowsWithTheHoursThatPass() {
        var track = MoonTrack()
        track.advance(hour: 0, speed: 0.3)
        track.advance(hour: 2, speed: 0.3)
        #expect(abs(track.pathDegrees - 126) < 1e-3)
        track.advance(hour: 4, speed: 0.3)
        #expect(abs(track.pathDegrees - 162) < 1e-3)
    }

    @Test func onlyTheHourOfDayCounts() {
        var track = MoonTrack()
        track.advance(hour: 20, speed: 0.3)
        // A full day later the hour is the same: nothing is added.
        track.advance(hour: 20, speed: 0.3)
        #expect(abs(track.pathDegrees - 90) < 1e-3)
        // A step back by 2 hours counts as 22 hours forward: 396 degrees.
        track.advance(hour: 18, speed: 0.3)
        #expect(abs(track.pathDegrees - 126) < 1e-3)
        track.advance(hour: .nan, speed: 0.3)
        #expect(abs(track.pathDegrees - 126) < 1e-3)
    }

    @Test func aNewPhaseWaitsUntilTheMoonIsHidden() {
        var track = MoonTrack()
        track.advance(hour: 0, speed: 0.3)
        update(&track, day: 0)
        #expect(track.phase == .full)
        // Day 3 starts three waning, but the moon stands at its top.
        update(&track, day: 3)
        #expect(track.phase == .full)
        // 90 + 18 * 3.9 = 160.2 degrees: past the moon's fade end, inside the mask's
        // half degree. With stars in the sky the mask still shows.
        track.advance(hour: 3.9, speed: 0.3)
        update(&track, day: 3)
        #expect(track.phase == .full)
        update(&track, day: 3, starsHidden: true)
        #expect(track.phase == .threeWaning)
    }

    @Test func theMaskHidesHalfADegreeLater() {
        var track = MoonTrack()
        track.advance(hour: 0, speed: 0.3)
        update(&track, day: 0)
        update(&track, day: 3)
        // 90 + 18 * 3.95 = 161.1 degrees: below the mask too.
        track.advance(hour: 3.95, speed: 0.3)
        update(&track, day: 3)
        #expect(track.phase == .threeWaning)
    }

    @Test func aLoadShowsTheNewPhaseAtOnce() {
        var track = MoonTrack()
        track.advance(hour: 0, speed: 0.3)
        update(&track, day: 0)
        update(&track, day: 6, atOnce: true)
        #expect(track.phase == .halfWaning)
        // A load of an earlier day goes back at once too.
        update(&track, day: 0, atOnce: true)
        #expect(track.phase == .full)
    }

    /// The reference game kept a waiting phase across a load of the same day and a trip
    /// into an interior, and swapped it only once the moon was hidden.
    @Test func aLoadKeepsAPhaseThatAlreadyWaits() {
        var track = MoonTrack()
        track.advance(hour: 0, speed: 0.3)
        update(&track, day: 0)
        update(&track, day: 3)
        #expect(track.phase == .full)
        update(&track, day: 3, atOnce: true)
        #expect(track.phase == .full)
        track.advance(hour: 3.95, speed: 0.3)
        update(&track, day: 3)
        #expect(track.phase == .threeWaning)
    }

    private func update(
        _ track: inout MoonTrack, day: Int, atOnce: Bool = false, starsHidden: Bool = false
    ) {
        track.updatePhase(
            day: day, phaseLengthDays: 3, tuning: secunda, sky: (atOnce, starsHidden)
        )
    }
}
