// Weather runtime coverage over synthetic fixtures only (never extracted game
// files, AGENTS.md "Legal & IP boundary"): time-of-day keyframe blend, resolved
// weather blend math, wind blending, region/climate selection semantics, the
// deterministic weighted pick, and the WeatherSystem transition machine.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyRenderCore
@testable import OpenSkyWeather
import OpenSkyWorldInterface
import simd
import Testing

struct WeatherRuntimeTests {
    // MARK: - Time-of-day weights

    @Test func timeOfDayWeightsPeakPerPhase() {
        // Default windows: sunrise 05-07 (mid 06), sunset 17-19 (mid 18).
        #expect(TimeOfDayWeights(hour: 0, timing: nil).night == 1)
        #expect(TimeOfDayWeights(hour: 12, timing: nil).day == 1)
        // The default windows widen to 04:30-07:00 and 17:00-19:30, so the peaks move.
        #expect(TimeOfDayWeights(hour: 5.75, timing: nil).sunrise == 1)
        #expect(TimeOfDayWeights(hour: 18.25, timing: nil).sunset == 1)
        #expect(TimeOfDayWeights(hour: 4.5, timing: nil).night == 1)
        #expect(TimeOfDayWeights(hour: 19.5, timing: nil).night == 1)
    }

    /// The sun-gaze hours use the climate's windows without the half-hour widening.
    @Test func theSunHoursRunFromSunriseBeginToSunsetEnd() {
        #expect(TimeOfDayWeights.isSunHours(5, timing: nil))
        #expect(TimeOfDayWeights.isSunHours(19, timing: nil))
        #expect(!TimeOfDayWeights.isSunHours(4.9, timing: nil))
        #expect(!TimeOfDayWeights.isSunHours(19.1, timing: nil))
    }

    @Test func theWeatherSystemAnswersTheSunHoursOfItsClimate() throws {
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x500)
        #expect(system.isSunHours(hour: 12))
        #expect(!system.isSunHours(hour: 2))
    }

    @Test func timeOfDayWeightsRampLinearly() {
        // Halfway from the sunset peak (18:15) to the widened end (19:30).
        let weights = TimeOfDayWeights(hour: 18.875, timing: nil)
        #expect(abs(weights.sunset - 0.5) < 1e-4)
        #expect(abs(weights.night - 0.5) < 1e-4)
        // A quarter of the way from the widened sunrise start (04:30) to its peak (05:45).
        let dawn = TimeOfDayWeights(hour: 4.8125, timing: nil)
        #expect(abs(dawn.sunrise - 0.25) < 1e-4)
        #expect(abs(dawn.night - 0.75) < 1e-4)
    }

    @Test func timeOfDayWeightsSumToOneAndWrap() {
        for hour in stride(from: -6 as Float, through: 30, by: 0.37) {
            let weights = TimeOfDayWeights(hour: hour, timing: nil)
            let sum = weights.sunrise + weights.day + weights.sunset + weights.night
            #expect(abs(sum - 1) < 1e-4, "weights at \(hour) summed to \(sum)")
        }
        // Midnight wrap: 24:00 resolves like 00:00.
        #expect(TimeOfDayWeights(hour: 24, timing: nil) == TimeOfDayWeights(hour: 0, timing: nil))
    }

    @Test func timeOfDayWeightsBlendChannels() {
        let noon = TimeOfDayWeights(hour: 12, timing: nil)
        // Full day -> picks the day value verbatim.
        #expect(noon.blend(1, 2, 3, 4) == 2)
        #expect(noon.blend(SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(1, 1, 1))
            == SIMD3(0, 1, 0))
    }

    // MARK: - Wind

    /// The new direction counts at once; only the speed mixes.
    @Test func windFromDataAndBlend() {
        let east = WindState(direction: SIMD2(1, 0), speed: 1, meanderRange: 20)
        let north = WindState(direction: SIMD2(0, 1), speed: 0.5, meanderRange: 40)
        let start = WindState.blend(east, north, 0)
        #expect(start == WindState(direction: SIMD2(0, 1), speed: 1, meanderRange: 40))
        #expect(WindState.blend(east, north, 0.5).speed == 0.75)
        #expect(WindState.blend(east, north, 1) == north)
    }

    /// The range counts half to each side, and particles blow a quarter turn from the rain.
    @Test func windTurnsInsideItsRange() {
        let wind = WindState(direction: SIMD2(1, 0), speed: 1, meanderRange: 180)
        #expect(simd_distance(wind.turned(byShare: 1).direction, SIMD2(0, 1)) < 1e-5)
        #expect(simd_distance(wind.turned(byShare: -1).direction, SIMD2(0, -1)) < 1e-5)
        #expect(wind.turned(byShare: 0) == wind)
        #expect(wind.particleDirection == SIMD2(0, 1))
    }

    @Test func aNewWeatherDrawsAWindTurnThatStays() throws {
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x500)
        system.forceWeather(FormID(0x100), transition: .instant)
        let turn = system.windTurn
        #expect(abs(turn) <= 1)
        system.update(hour: 12)
        system.forceWeather(FormID(0x100), transition: .instant)
        #expect(system.windTurn == turn)
        system.forceWeather(FormID(0x200), transition: .timed)
        #expect(system.windTurn != turn)
    }

    // MARK: - Resolved blend

    @Test func resolvedBlendEndpointsAndMonotonic() throws {
        let low = try Self.store().weather(FormID(0x100))
        let high = try Self.store().weather(FormID(0x200))
        let a = try ResolvedWeather.resolve(#require(low), hour: 12, timing: nil)
        let b = try ResolvedWeather.resolve(#require(high), hour: 12, timing: nil)
        // Endpoints land on each source's sky palette exactly (mix at 0/1).
        #expect(ResolvedWeather.blend(a, b, 0).skyUpper == a.skyUpper)
        #expect(ResolvedWeather.blend(a, b, 1).skyUpper == b.skyUpper)
        // skyUpper.day differs (0x40 vs 0x80); blend is monotone across t.
        var previous = ResolvedWeather.blend(a, b, 0).skyUpper.x
        for step in 1 ... 10 {
            let value = ResolvedWeather.blend(a, b, Float(step) / 10).skyUpper.x
            #expect(value >= previous - 1e-6)
            previous = value
        }
    }

    @Test func moonGlareResolvesByHourAndBlends() throws {
        let low = try #require(Self.store().weather(FormID(0x100)))
        let high = try #require(Self.store().weather(FormID(0x200)))
        let a = ResolvedWeather.resolve(low, hour: 0, timing: nil)
        let b = ResolvedWeather.resolve(high, hour: 0, timing: nil)
        #expect(abs(a.moonGlare.x - Float(0x40) / 255) < 1e-5)
        #expect(ResolvedWeather.resolve(low, hour: 12, timing: nil).moonGlare == .zero)
        let half = ResolvedWeather.blend(a, b, 0.5).moonGlare.x
        #expect(abs(half - (a.moonGlare.x + b.moonGlare.x) / 2) < 1e-5)
    }

    @Test func resolvedFogBlendsDayNight() throws {
        let weather = try #require(Self.store().weather(FormID(0x100)))
        let day = ResolvedWeather.resolve(weather, hour: 12, timing: nil)
        let night = ResolvedWeather.resolve(weather, hour: 0, timing: nil)
        #expect(day.fogEnabled)
        // FNAM day near 100 / night near 400 -> day resolves nearer.
        #expect(day.fogNearDistance < night.fogNearDistance)
        #expect(abs(day.fogNearDistance - 100) < 1e-3)
        #expect(abs(night.fogNearDistance - 400) < 1e-3)
    }

    // MARK: - Selection

    @Test func climateFallbackWhenNoRegions() throws {
        let store = try Self.store()
        let pool = WeatherSelection.candidates(worldspace: 0x500, regionIDs: [], store: store)
        #expect(pool.map(\.weather) == [FormID(0x100), FormID(0x200)])
    }

    @Test func regionOverrideReplacesClimate() throws {
        let store = try Self.store()
        // Region 0x400 (priority 5, override on) lists only weather B.
        let pool = WeatherSelection.candidates(
            worldspace: 0x500, regionIDs: [FormID(0x400)], store: store
        )
        #expect(pool.map(\.weather) == [FormID(0x200)])
    }

    @Test func regionWithoutOverrideAppendsClimate() throws {
        let store = try Self.store()
        // Region 0x401 (priority 3, override off) lists weather A, then climate.
        let pool = WeatherSelection.candidates(
            worldspace: 0x500, regionIDs: [FormID(0x401)], store: store
        )
        #expect(pool.first?.weather == FormID(0x100))
        #expect(pool.count == 3) // region A + climate A,B
    }

    @Test func highestPriorityRegionWins() throws {
        let store = try Self.store()
        // Both regions apply; 0x400 (priority 5, override) beats 0x401 (3).
        let pool = WeatherSelection.candidates(
            worldspace: 0x500, regionIDs: [FormID(0x401), FormID(0x400)], store: store
        )
        #expect(pool.map(\.weather) == [FormID(0x200)])
    }

    // MARK: - Weighted pick

    @Test func pickIsDeterministicPerSeed() {
        let pool = [
            WeightedWeather(weather: FormID(0x100), chance: 70),
            WeightedWeather(weather: FormID(0x200), chance: 30)
        ]
        for seed in UInt64(0) ..< 20 {
            #expect(WeatherSelection.pick(from: pool, seed: seed)
                == WeatherSelection.pick(from: pool, seed: seed))
        }
    }

    @Test func pickHonorsWeights() {
        let pool = [
            WeightedWeather(weather: FormID(0x100), chance: 70),
            WeightedWeather(weather: FormID(0x200), chance: 30)
        ]
        var counts: [FormID: Int] = [:]
        for seed in UInt64(0) ..< 4000 {
            if let pick = WeatherSelection.pick(from: pool, seed: seed) {
                counts[pick, default: 0] += 1
            }
        }
        let a = counts[FormID(0x100)] ?? 0
        let b = counts[FormID(0x200)] ?? 0
        #expect(a > b, "70-chance weather should win more often (\(a) vs \(b))")
        #expect(b > 0, "30-chance weather should still appear")
    }

    @Test func pickFallsBackToUniformWhenAllZero() {
        let pool = [
            WeightedWeather(weather: FormID(0x100), chance: 0),
            WeightedWeather(weather: FormID(0x200), chance: 0)
        ]
        #expect(WeatherSelection.pick(from: pool, seed: 7) != nil)
        #expect(WeatherSelection.pick(from: [], seed: 7) == nil)
    }

    @Test func precipitationPresetsPreferStableIDsThenClassification() throws {
        let store = try Self.presetStore()
        #expect(store.weather(for: .clear)?.editorID == "SkyrimClear")
        #expect(store.weather(for: .rain)?.editorID == "AlternateRain")
        #expect(store.weather(for: .snow)?.editorID == "SkyrimStormSnow")
    }

    // MARK: - WeatherSystem transitions

    @Test func forceInstantSnaps() throws {
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x500)
        system.forceWeather(FormID(0x200), transition: .instant)
        system.update(hour: 12)
        #expect(system.currentWeatherID == FormID(0x200))
        #expect(system.transitionFraction == 1)
    }

    @Test func resumeAutomaticSnapsFromTheForcedWeatherToThePlacesPick() throws {
        let fresh = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x500)
        fresh.update(hour: 12)
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x500)
        system.forceWeather(FormID(0x200), transition: .instant)
        system.forceWeather(FormID(0x100), transition: .timed)
        system.resumeAutomatic()
        system.update(hour: 12)
        #expect(system.forced == nil)
        #expect(system.transitionFraction == 1)
        #expect(system.currentWeatherID == fresh.currentWeatherID)
    }

    @Test func forceTimedBlendsFromCurrentToTarget() throws {
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x500)
        system.forceWeather(FormID(0x100), transition: .instant)
        system.update(hour: 12)
        let windA = system.currentWind

        // B has a higher wind speed (0xFF vs 0x40); transition A -> B over time.
        system.forceWeather(FormID(0x200), transition: .timed)
        system.update(hour: 12)
        #expect(system.transitionFraction == 0)
        #expect(system.outgoingWeatherID == FormID(0x100))
        #expect(abs(system.currentWind.speed - windA.speed) < 1e-4, "t=0 wind is still A")

        // Advance well past the derived duration -> fully settled on B.
        system.update(hour: 12, elapsedGameHours: 1)
        #expect(system.transitionFraction == 1)
        #expect(system.outgoingWeatherID == nil)
        #expect(system.currentWeatherID == FormID(0x200))
        #expect(system.currentWind.speed > windA.speed)
    }

    @Test func pausedTransitionFreezesBlendUntilResumed() throws {
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x500)
        system.forceWeather(FormID(0x100), transition: .instant)
        system.update(hour: 12)
        system.forceWeather(FormID(0x200), transition: .timed)
        system.update(hour: 12, elapsedGameHours: 0.01)
        let pausedFraction = system.transitionFraction
        #expect(pausedFraction > 0 && pausedFraction < 1)

        system.transitionsPaused = true
        system.update(hour: 12, elapsedGameHours: 1)
        #expect(system.transitionFraction == pausedFraction)

        system.transitionsPaused = false
        system.update(hour: 12, elapsedGameHours: 1)
        #expect(system.transitionFraction == 1)
    }

    @Test func autoRerollAdvancesWithElapsedGameHours() throws {
        // Elapsed game hours from the game clock drive the reroll cadence.
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x500)
        system.update(hour: 8) // settle the initial pick
        let settled = system.currentWeatherID
        #expect(settled != nil)

        // A static clock never elapses hours, so no reroll ever fires.
        system.update(hour: 8)
        #expect(system.currentWeatherID == settled)
        #expect(system.transitionFraction == 1)

        // Hours accumulate across updates and reroll at the 6-hour cadence.
        system.update(hour: 10, elapsedGameHours: 3)
        #expect(system.transitionFraction == 1, "below the cadence: no reroll yet")
        system.update(hour: 13, elapsedGameHours: 3.5)
        #expect(system.currentWeatherID != nil)
        #expect(system.resolvedWeather != nil)
    }

    @Test func inactiveWorldspaceResolvesNil() throws {
        // Worldspace with no climate + no regions -> no candidates -> nil.
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x999)
        system.update(hour: 12)
        #expect(system.resolvedWeather == nil)
        #expect(system.currentWind == .calm)
    }
}

/// Synthetic weather plugin fixtures, in an extension so they stay off the test
/// struct's body-length budget.
extension WeatherRuntimeTests {
    static func store(volatility: UInt8? = nil) throws -> WeatherStore {
        try WeatherStore(file: ESMFile(data: plugin(volatility: volatility)))
    }

    static func presetStore() throws -> WeatherStore {
        let records = weather(
            formID: 0x600,
            skyUpperDay: 0x40,
            windSpeed: 0,
            transDelta: 0x33,
            editorID: "SkyrimClear",
            precipitationFlag: 0x01
        ) + weather(
            formID: 0x601,
            skyUpperDay: 0x40,
            windSpeed: 0,
            transDelta: 0x33,
            editorID: "AlternateRain",
            precipitationFlag: 0x04
        ) + weather(
            formID: 0x602,
            skyUpperDay: 0x40,
            windSpeed: 0,
            transDelta: 0x33,
            editorID: "SkyrimStormSnow",
            precipitationFlag: 0x08
        )
        let plugin = ESMFixture.tes4() + ESMFixture.topGroup("WTHR", contents: records)
        return try WeatherStore(file: ESMFile(data: plugin))
    }

    /// Plugin with two weathers, one climate, two regions, one worldspace.
    private static func plugin(volatility: UInt8?) -> Data {
        let weathers = ESMFixture.topGroup(
            "WTHR",
            contents: weather(
                formID: 0x100,
                skyUpperDay: 0x40,
                windSpeed: 0x40,
                transDelta: 0x33
            )
                + weather(
                    formID: 0x200,
                    skyUpperDay: 0x80,
                    windSpeed: 0xFF,
                    transDelta: 0xFF
                )
        )
        let climates = ESMFixture.topGroup(
            "CLMT",
            contents: climate(
                formID: 0x300,
                list: [(0x100, 70), (0x200, 30)],
                volatility: volatility
            )
        )
        let regions = ESMFixture.topGroup(
            "REGN",
            contents: region(
                formID: 0x400,
                world: 0x500,
                priority: 5,
                override: true,
                list: [(0x200, 100)]
            )
                + region(
                    formID: 0x401,
                    world: 0x500,
                    priority: 3,
                    override: false,
                    list: [(0x100, 100)]
                )
        )
        let worlds = ESMFixture.topGroup(
            "WRLD",
            contents: worldspace(formID: 0x500, climate: 0x300)
        )
        return ESMFixture.tes4() + weathers + climates + regions + worlds
    }

    private static func weather(
        formID: UInt32,
        skyUpperDay: UInt8,
        windSpeed: UInt8,
        transDelta: UInt8,
        editorID: String? = nil,
        precipitationFlag: UInt8 = 0
    ) -> Data {
        // NAM0: 17 components; component 0 (sky-upper) day = grey skyUpperDay.
        var nam0 = Data()
        for index in 0 ..< 17 {
            if index == 0 {
                nam0.append(contentsOf: [0, 0, 0, 0]) // sunrise
                nam0.append(contentsOf: [skyUpperDay, skyUpperDay, skyUpperDay, 0]) // day
                nam0.append(contentsOf: [0, 0, 0, 0]) // sunset
                nam0.append(contentsOf: [0, 0, 0, 0]) // night
            } else if index == 16 {
                nam0.append(Data(count: 12))
                nam0.append(contentsOf: [skyUpperDay, 0, 0, 0]) // moon glare, night
            } else {
                nam0.append(Data(count: 16))
            }
        }
        var fnam = Data()
        for value: Float in [100, 2000, 400, 3000, 1, 1, 1, 1] {
            fnam.appendFloat32(value)
        }
        var data = Data([windSpeed, 0, 0, transDelta, 0, 0, 0, 0, 0, 0, 15, 0, 0, 0, 0, 0, 0])
        data[11] = precipitationFlag
        data.append(64) // wind direction
        data.append(32) // wind direction range
        let fields = ESMFixture.field(
            "EDID", ESMFixture.zstring(editorID ?? "WTHR\(formID)")
        )
            + ESMFixture.field("NAM0", nam0)
            + ESMFixture.field("FNAM", fnam)
            + ESMFixture.field("DATA", data)
        return ESMFixture.record("WTHR", formID: formID, data: fields)
    }

    private static func climate(
        formID: UInt32, list: [(UInt32, UInt32)], volatility: UInt8?
    ) -> Data {
        var wlst = Data()
        for (weather, chance) in list {
            wlst.appendUInt32(weather)
            wlst.appendUInt32(chance)
            wlst.appendUInt32(0) // global
        }
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("CLMT\(formID)"))
            + ESMFixture.field("WLST", wlst)
        if let volatility {
            // Sunrise 05:30-06:00 and sunset 17:30-18:00, in 10-minute units.
            fields += ESMFixture.field("TNAM", Data([33, 36, 105, 108, volatility, 3]))
        }
        return ESMFixture.record("CLMT", formID: formID, data: fields)
    }

    private static func region(
        formID: UInt32, world: UInt32, priority: UInt8, override: Bool = false, list: [(
            UInt32,
            UInt32
        )]
    ) -> Data {
        var wnam = Data()
        wnam.appendUInt32(world)
        var rdat = Data()
        rdat.appendUInt32(3) // weather area type
        rdat.append(override ? 0x01 : 0x00) // flags
        rdat.append(priority)
        rdat.appendUInt16(0)
        var rdwt = Data()
        for (weather, chance) in list {
            rdwt.appendUInt32(weather)
            rdwt.appendUInt32(chance)
            rdwt.appendUInt32(0) // global
        }
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("REGN\(formID)"))
            + ESMFixture.field("WNAM", wnam)
            + ESMFixture.field("RDAT", rdat)
            + ESMFixture.field("RDWT", rdwt)
        return ESMFixture.record("REGN", formID: formID, data: fields)
    }

    private static func worldspace(formID: UInt32, climate: UInt32) -> Data {
        var cnam = Data()
        cnam.appendUInt32(climate)
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("TestWorld"))
            + ESMFixture.field("CNAM", cnam)
        return ESMFixture.record("WRLD", formID: formID, data: fields)
    }
}

// MARK: - An interior with no sky

extension WeatherRuntimeTests {
    /// 0x100 fading into 0x200, with the player in an interior without a sky.
    private static func halfway() throws -> WeatherSystem {
        let system = try WeatherSystem(store: store(), worldspaceFormID: 0x500)
        system.forceWeather(FormID(0x100), transition: .instant)
        system.forceWeather(FormID(0x200), transition: .timed)
        system.update(hour: 12)
        return system
    }

    @Test func theTransitionStandsStillAndCatchesUpOutside() throws {
        let system = try Self.halfway()
        system.holdStill(hour: 13, elapsedGameHours: 1)
        #expect(system.transitionFraction == 0)
        #expect(system.outgoingWeatherID == FormID(0x100))
        #expect(system.windSpeed == system.currentWind.speed)
        system.update(hour: 13)
        #expect(system.transitionFraction == 1)
        #expect(system.currentWeatherID == FormID(0x200))
    }

    @Test func theHeldHoursSurviveASave() throws {
        let system = try Self.halfway()
        system.holdStill(hour: 13, elapsedGameHours: 1)
        let loaded = try WeatherSystem(store: Self.store(), worldspaceFormID: 0x500)
        loaded.restore(system.savedState())
        loaded.update(hour: 13)
        #expect(loaded.transitionFraction == 1)
    }
}
