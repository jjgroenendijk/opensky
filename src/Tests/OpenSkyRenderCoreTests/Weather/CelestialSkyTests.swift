// The sun path, the light, the moon phases and fades, the star turn, and the aurora
// fade, over synthetic CLMT and WTHR records.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyRenderCore
import simd
import Testing

struct CelestialSkyTests {
    private typealias Fixture = ESMFixture

    // MARK: - Sun

    /// The fixture's horizon hours are 7 and 19 with a half-hour fade, so the disc's day
    /// runs from 6.75 to 19.25 and peaks at 13.
    @Test func theSunRunsATriangleFromEastToWest() throws {
        let climate = try Self.climate()
        let rise = sky(hour: 6.75, climate: climate).sunDirection
        let noon = sky(hour: 13, climate: climate).sunDirection
        let set = sky(hour: 19.25, climate: climate).sunDirection
        #expect(rise.x > 0.99 && abs(rise.z) < 1e-4)
        #expect(noon.z > 0.99 && noon.y > 0)
        #expect(set.x < -0.99 && abs(set.z) < 1e-4)
        // Halfway up the morning the height equals the east reach: a straight edge.
        let morning = sky(hour: 9.875, climate: climate).sunDirection
        #expect(abs(morning.x - morning.z) < 1e-4)
        // By night it runs back east, overhead in the middle of the night, unseen.
        let midnight = sky(hour: 1, climate: climate)
        #expect(midnight.sunDirection.z > 0.99 && midnight.sunAlpha == 0)
    }

    @Test func theSunDiscFadesAcrossTheHorizonHours() throws {
        let climate = try Self.climate()
        #expect(sky(hour: 1, climate: climate).sunAlpha == 0)
        #expect(sky(hour: 13, climate: climate).sunAlpha == 1)
        #expect(abs(sky(hour: 7, climate: climate).sunAlpha - 0.5) < 1e-4)
        #expect(abs(sky(hour: 19, climate: climate).sunAlpha - 0.5) < 1e-4)
    }

    /// The sky dome mode keeps the sun's path and drops its disc and glare.
    @Test func theSkyWithoutTheSunKeepsItsPathAndDropsItsDisc() throws {
        let noon = try sky(hour: 13, climate: Self.climate())
        let dome = noon.withoutSun()
        #expect(dome.sunAlpha == 0 && dome.weatherGlare == 0)
        #expect(dome.sunTexture == nil && dome.glareTexture == nil)
        #expect(dome.sunDirection == noon.sunDirection)
        #expect(dome.lightDirection == noon.lightDirection)
    }

    @Test func theLightComesFromAFixedHeightAndHasNoJumpAtSunset() throws {
        let climate = try Self.climate()
        // fSunDirXExtreme 200 over fSunXExtreme 400 halves the east part; the height is
        // -fSunZExtreme, 150, so the light is never lower than about 37 degrees.
        let noon = sky(hour: 13, climate: climate).lightDirection
        #expect(simd_distance(noon, simd_normalize(SIMD3(0, -20, -150))) < 1e-4)
        for hour in stride(from: Float(0), to: 24, by: 0.25) {
            let light = sky(hour: hour, climate: climate).lightDirection
            #expect(-light.z > sin(36 * Float.pi / 180), "light too low at \(hour)")
        }
        let before = sky(hour: 19.24, climate: climate).lightDirection
        let after = sky(hour: 19.26, climate: climate).lightDirection
        #expect(simd_distance(before, after) < 0.01)
    }

    /// The height is the setting's, also for one that puts the light close to the horizon.
    @Test func aLowLightSettingIsNotRaised() throws {
        var settings = SkySettings.vanilla
        settings.sunZExtreme = -10
        let morning = try sky(hour: 6.75, climate: Self.climate(), settings: settings)
        #expect(simd_distance(
            morning.lightDirection, simd_normalize(SIMD3(-200, -20, -10))
        ) < 1e-4)
        #expect(CelestialSky.lightSource(.zero) == SIMD3(0, 0, 1))
    }

    @Test func glareTakesTheWeatherValue() throws {
        let climate = try Self.climate()
        let bright = try Self.weather(sunGlare: 0xFF)
        let dull = try Self.weather(sunGlare: 0)
        #expect(sky(hour: 13, climate: climate, weathers: [(bright, 1)]).weatherGlare == 1)
        #expect(sky(hour: 13, climate: climate, weathers: [(dull, 1)]).weatherGlare == 0)
    }

    @Test func sunDistanceFollowsThePathTriangle() throws {
        let climate = try Self.climate()
        // Overhead and at the horizon the disc is about 402 units out, halfway about 285.
        for hour in stride(from: Float(8), through: 18, by: 1) {
            let distance = sky(hour: hour, climate: climate).sunDistance
            #expect(distance > 280 && distance < 403, "distance \(distance) at \(hour)")
        }
    }

    // MARK: - Moons

    @Test func moonPhasesStepByThePhaseLength() {
        #expect(MoonPhase.at(daysPassed: 0, phaseLengthDays: 3) == .full)
        #expect(MoonPhase.at(daysPassed: 3.5, phaseLengthDays: 3) == .threeWaning)
        #expect(MoonPhase.at(daysPassed: 12, phaseLengthDays: 3) == .new)
        #expect(MoonPhase.at(daysPassed: 24, phaseLengthDays: 3) == .full)
        #expect(MoonPhase.at(daysPassed: -1, phaseLengthDays: 3) == .threeWaxing)
        #expect(MoonPhase.at(daysPassed: 40, phaseLengthDays: 0) == .full)
    }

    @Test func theSkyReadsTheMoonsFromTheirTracks() throws {
        let climate = try Self.climate(moons: 0xC3)
        var tracks = MoonTracks()
        let time: (hour: Float, daysPassed: Float) = (2, 6.1)
        tracks.advance(to: time, climate: climate, settings: .vanilla, starsHidden: false)
        #expect(!tracks.swapsAtOnce)
        // Day 9 is one waning, but both moons are in view, so they keep half waning.
        tracks.advance(to: (3, 9.2), climate: climate, settings: .vanilla, starsHidden: false)
        let sky = CelestialSky.resolve(
            at: (3, 9.2), climate: climate, weathers: [], settings: .vanilla, moonTracks: tracks
        )
        #expect(sky.moons.map(\.phase) == [.halfWaning, .halfWaning])
        // Masser: 90 + 15 * 3 = 135 degrees along its path.
        #expect(abs((tracks.track(.masser)?.pathDegrees ?? 0) - 135) < 1e-3)
        let fresh = self.sky(hour: 3, climate: climate, days: 9.2)
        #expect(fresh.moons.map(\.phase) == [.oneWaning, .oneWaning])
        #expect(simd_distance(fresh.moons[0].direction, sky.moons[0].direction) < 1e-5)
    }

    @Test func aClimateWithoutAMoonDropsItsTrack() throws {
        var tracks = MoonTracks()
        let time: (hour: Float, daysPassed: Float) = (2, 0)
        try tracks.advance(
            to: time, climate: Self.climate(moons: 0xC3), settings: .vanilla, starsHidden: false
        )
        #expect(tracks.track(.masser) != nil)
        try tracks.advance(
            to: time, climate: Self.climate(moons: 0x83), settings: .vanilla, starsHidden: false
        )
        #expect(tracks.track(.masser) == nil && tracks.track(.secunda) != nil)
        tracks.advance(to: time, climate: nil, settings: .vanilla, starsHidden: false)
        #expect(tracks.track(.secunda) == nil)
    }

    @Test func theClimateNamesWhichMoonsShowAndTheirTextures() throws {
        let both = try sky(hour: 1, climate: Self.climate(moons: 0xC3), days: 6.5)
        #expect(both.moons.map(\.moon) == [.masser, .secunda])
        #expect(both.moons.map(\.texture) == [
            "sky\\masser_half_wan.dds",
            "sky\\secunda_half_wan.dds"
        ])
        // iMasserSize 90 is the half width of a card 512 units out.
        #expect(abs(both.moons[0].halfSize - 90.0 / 512) < 1e-6)
        let secundaOnly = try sky(hour: 1, climate: Self.climate(moons: 0x83))
        #expect(secundaOnly.moons.map(\.moon) == [.secunda])
    }

    @Test func theStarsFadeOutAcrossTheWidenedSunrise() {
        func fade(_ hour: Float) -> Float {
            CelestialSky.resolve(
                at: (hour, 0), climate: nil, weathers: [], settings: .vanilla
            ).starsTimeFade
        }
        // Default windows: sunrise 05:00-07:00, widened to 04:30, middle 05:45.
        #expect(fade(2) == 1)
        #expect(abs(fade(5.125) - 0.5) < 1e-5)
        #expect(fade(12) == 0)
        #expect(fade(19.5) == 1)
    }

    @Test func aMoonFadesByItsHeightAlongItsTiltedPath() {
        let tuning = SkySettings.vanilla.masser
        func fade(pathHeight degrees: Float) -> Float {
            CelestialSky.moonFade(pathAngle: degrees * .pi / 180, tuning: tuning)
        }
        #expect(fade(pathHeight: 10) == 0)
        #expect(fade(pathHeight: 20) == 0)
        #expect(abs(fade(pathHeight: 27.5) - 0.5) < 1e-4)
        #expect(fade(pathHeight: 35) == 1)
        #expect(fade(pathHeight: 145) == 1)
        #expect(fade(pathHeight: -30) == 0)
        // The game showed Masser at alpha 0.674 at 24.3 degrees of elevation.
        let direction = CelestialSky.moonDirection(pathAngle: 30.2 * .pi / 180, tuning: tuning)
        #expect(abs(asin(direction.z) * 180 / .pi - 24.3) < 0.1)
        #expect(abs(fade(pathHeight: 30.2) - 0.68) < 0.01)
    }

    @Test func masserFollowsThePathMeasuredInTheGame() throws {
        let climate = try Self.climate(moons: 0xC3)
        func degrees(hour: Float) throws -> (elevation: Float, azimuth: Float) {
            let direction = try #require(sky(hour: hour, climate: climate, days: 25).moons.first)
                .direction
            let azimuth = atan2(direction.x, direction.y) * 180 / .pi
            return (asin(direction.z) * 180 / .pi, azimuth < 0 ? azimuth + 360 : azimuth)
        }
        // Reference game, day 25: Masser highest in the east at midnight, rising at 18:00.
        let midnight = try degrees(hour: 0)
        #expect(abs(midnight.elevation - 55) < 0.2 && abs(midnight.azimuth - 90) < 0.2)
        let rising = try degrees(hour: 18)
        #expect(abs(rising.elevation) < 0.2 && abs(rising.azimuth - 35) < 0.2)
    }

    // MARK: - Fixtures

    private func sky(
        hour: Float, climate: Climate, days: Float = 0,
        weathers: [(Weather, Float)] = [], settings: SkySettings = .vanilla
    ) -> CelestialSky {
        CelestialSky.resolve(
            at: (hour, days), climate: climate,
            weathers: weathers.map { (weather: $0.0, weight: $0.1) }, settings: settings
        )
    }

    /// Sunrise 06:00-08:00 and sunset 18:00-20:00: the sun is on the horizon at 07:00 and 19:00.
    private static func climate(moons: UInt8 = 0xC3) throws -> Climate {
        let fields = Fixture.field("EDID", Fixture.zstring("TestClimate"))
            + Fixture.field("FNAM", Fixture.zstring("Sky\\Sun.dds"))
            + Fixture.field("GNAM", Fixture.zstring("Sky\\SunGlare.dds"))
            + Fixture.field("MODL", Fixture.zstring("Sky\\Stars.nif"))
            + Fixture.field("TNAM", Data([36, 48, 108, 120, 50, moons]))
        return try Climate(record: Fixture.parseRecord(
            Fixture.record("CLMT", formID: 0x30, data: fields)
        ))
    }

    private static func weather(
        sunGlare: UInt8 = 0, flags: UInt8 = 0, aurora: String? = nil
    ) throws -> Weather {
        let data = Data([0, 0, 0, 0, sunGlare, 0, 0, 0, 0, 0, 15, flags, 0, 0, 0, 0, 0, 0, 0])
        var fields = Fixture.field("EDID", Fixture.zstring("TestWeather"))
            + Fixture.field("DATA", data)
        if let aurora {
            fields += Fixture.field("MODL", Fixture.zstring(aurora))
        }
        return try Weather(record: Fixture.parseRecord(
            Fixture.record("WTHR", formID: 0x40, data: fields)
        ))
    }
}
