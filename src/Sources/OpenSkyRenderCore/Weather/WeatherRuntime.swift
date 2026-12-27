// Weather value types: time-of-day blends, the resolved sky/fog/ambient snapshot,
// wind, the WTHR/CLMT/REGN index, and selection. Selection follows xEdit REGN rules
// with the WRLD CNAM climate as fallback (docs/skyrim/sky/weather.md). `WeatherSystem` holds state.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyShaderTypes
import simd

/// Four time-of-day weights (sunrise/day/sunset/night) summing to 1, derived
/// from the current hour and the climate's sunrise/sunset windows. Applying the
/// same weights to any four keyframes (colors, fog, DALC) keeps every channel
/// in lockstep across the day.
nonisolated public struct TimeOfDayWeights: Equatable, Sendable {
    public let sunrise: Float
    public let day: Float
    public let sunset: Float
    public let night: Float

    /// Default windows (hours) when a climate has no TNAM timing: sunrise
    /// 05:00-07:00, sunset 17:00-19:00. Chosen as sane vanilla-like midpoints;
    /// real timing overrides them per climate.
    static let defaultSunrise: (begin: Float, end: Float) = (5, 7)
    static let defaultSunset: (begin: Float, end: Float) = (17, 19)

    public init(sunrise: Float, day: Float, sunset: Float, night: Float) {
        self.sunrise = sunrise
        self.day = day
        self.sunset = sunset
        self.night = night
    }

    /// The game starts the sunrise blend this many hours before the climate's sunrise and
    /// ends the sunset blend this many hours after its sunset.
    static let twilightExtension: Float = 0.5

    /// Piecewise linear blend: night until the widened sunrise begins, a tent peaking the
    /// sunrise keyframe at the window's middle, full day between the windows, a tent
    /// peaking sunset, and night after the widened sunset ends. Only ever two adjacent
    /// keyframes are non-zero.
    public init(hour: Float, timing: Climate.Timing?) {
        let hour = TimeOfDayWeights.wrap(hour)
        let windows = TimeOfDayWeights.windows(timing: timing)
        let sunriseBegin = max(windows.sunriseBegin - TimeOfDayWeights.twilightExtension, 0)
        let sunriseEnd = windows.sunriseEnd
        let sunsetBegin = windows.sunsetBegin
        let sunsetEnd = min(windows.sunsetEnd + TimeOfDayWeights.twilightExtension, 23.99)
        let sunriseMid = (sunriseBegin + sunriseEnd) / 2
        let sunsetMid = (sunsetBegin + sunsetEnd) / 2

        if hour <= sunriseBegin || hour >= sunsetEnd {
            self.init(sunrise: 0, day: 0, sunset: 0, night: 1)
        } else if hour < sunriseMid {
            let time = TimeOfDayWeights.ramp(hour, sunriseBegin, sunriseMid)
            self.init(sunrise: time, day: 0, sunset: 0, night: 1 - time)
        } else if hour < sunriseEnd {
            let time = TimeOfDayWeights.ramp(hour, sunriseMid, sunriseEnd)
            self.init(sunrise: 1 - time, day: time, sunset: 0, night: 0)
        } else if hour <= sunsetBegin {
            self.init(sunrise: 0, day: 1, sunset: 0, night: 0)
        } else if hour < sunsetMid {
            let time = TimeOfDayWeights.ramp(hour, sunsetBegin, sunsetMid)
            self.init(sunrise: 0, day: 1 - time, sunset: time, night: 0)
        } else {
            let time = TimeOfDayWeights.ramp(hour, sunsetMid, sunsetEnd)
            self.init(sunrise: 0, day: 0, sunset: 1 - time, night: time)
        }
    }

    /// 0-1 daylight amount for the day/night-only fog pairs: full day counts 1,
    /// the twilight ramps count half, night counts 0.
    var daylight: Float {
        day + 0.5 * sunrise + 0.5 * sunset
    }

    public func blend(
        _ sunriseValue: SIMD3<Float>,
        _ dayValue: SIMD3<Float>,
        _ sunsetValue: SIMD3<Float>,
        _ nightValue: SIMD3<Float>
    ) -> SIMD3<Float> {
        sunrise * sunriseValue + day * dayValue + sunset * sunsetValue + night * nightValue
    }

    public func blend(
        _ sunriseValue: Float, _ dayValue: Float, _ sunsetValue: Float, _ nightValue: Float
    ) -> Float {
        sunrise * sunriseValue + day * dayValue + sunset * sunsetValue + night * nightValue
    }

    /// The hours the sun crosses the horizon: the middle of the sunrise and sunset windows.
    static func horizonHours(timing: Climate.Timing?) -> (rise: Float, set: Float) {
        let windows = windows(timing: timing)
        return (
            (windows.sunriseBegin + windows.sunriseEnd) / 2,
            (windows.sunsetBegin + windows.sunsetEnd) / 2
        )
    }

    /// Whether `hour` is from the climate's sunrise begin to its sunset end, both included,
    /// without the twilight extension.
    public static func isSunHours(_ hour: Float, timing: Climate.Timing?) -> Bool {
        let windows = windows(timing: timing)
        return (windows.sunriseBegin ... windows.sunsetEnd).contains(wrap(hour))
    }

    /// Sunrise/sunset window bounds in hours.
    private struct Windows {
        let sunriseBegin: Float
        let sunriseEnd: Float
        let sunsetBegin: Float
        let sunsetEnd: Float
    }

    private static let defaultWindows = Windows(
        sunriseBegin: defaultSunrise.begin, sunriseEnd: defaultSunrise.end,
        sunsetBegin: defaultSunset.begin, sunsetEnd: defaultSunset.end
    )

    private static func windows(timing: Climate.Timing?) -> Windows {
        guard let timing else { return defaultWindows }
        let sunriseBegin = Float(timing.sunriseBegin) / 60
        let sunriseEnd = Float(timing.sunriseEnd) / 60
        let sunsetBegin = Float(timing.sunsetBegin) / 60
        let sunsetEnd = Float(timing.sunsetEnd) / 60
        // Reject non-monotone timing (modder quirk) rather than divide by a
        // zero/negative window: fall back to the defaults.
        guard
            sunriseBegin < sunriseEnd, sunriseEnd < sunsetBegin, sunsetBegin < sunsetEnd,
            sunriseBegin >= 0, sunsetEnd <= 24
        else { return defaultWindows }
        return Windows(
            sunriseBegin: sunriseBegin, sunriseEnd: sunriseEnd,
            sunsetBegin: sunsetBegin, sunsetEnd: sunsetEnd
        )
    }

    /// Linear across [lower, upper]; degenerate window -> 1 (fully arrived).
    private static func ramp(_ value: Float, _ lower: Float, _ upper: Float) -> Float {
        guard upper > lower else { return 1 }
        return simd_clamp((value - lower) / (upper - lower), 0, 1)
    }

    private static func wrap(_ hour: Float) -> Float {
        let modulo = hour.truncatingRemainder(dividingBy: 24)
        return modulo < 0 ? modulo + 24 : modulo
    }
}

/// Published wind for precipitation, grass, particles, and later audio. Vector
/// form keeps blends across transitions continuous through direction wrap.
nonisolated public struct WindState: Equatable, Sendable {
    /// Unit direction that rain and snow drift toward, in the worldspace XY plane.
    public let direction: SIMD2<Float>
    /// 0-1 wind speed (WTHR DATA Wind Speed).
    public let speed: Float
    /// Degrees around `direction`, half to each side (WTHR DATA Wind Direction Range).
    public let meanderRange: Float

    public static let calm = WindState(direction: SIMD2(1, 0), speed: 0, meanderRange: 0)

    /// From a weather's DATA block; nil data -> calm. Direction degrees map to
    /// an XY unit vector (0 deg = +X, growing counter-clockwise).
    public static func from(_ data: Weather.WeatherData?) -> WindState {
        guard let data else { return .calm }
        let radians = data.windDirection * Float.pi / 180
        return WindState(
            direction: SIMD2(cos(radians), sin(radians)),
            speed: simd_clamp(data.windSpeed, 0, 1),
            meanderRange: data.windDirectionRange
        )
    }

    /// A weather change: the wind has the new direction at once, and only its speed mixes
    /// (docs/skyrim/sky/weather.md#wind).
    public static func blend(_ lhs: WindState, _ rhs: WindState, _ time: Float) -> WindState {
        let time = simd_clamp(time, 0, 1)
        return WindState(
            direction: rhs.direction, speed: simd_mix(lhs.speed, rhs.speed, time),
            meanderRange: rhs.meanderRange
        )
    }

    /// The wind at a drawn angle: `share`, -1 to 1, of the range to each side.
    public func turned(byShare share: Float) -> WindState {
        let angle = share * meanderRange / 2 * .pi / 180
        return WindState(
            direction: SIMD2(
                direction.x * cos(angle) - direction.y * sin(angle),
                direction.x * sin(angle) + direction.y * cos(angle)
            ),
            speed: speed, meanderRange: meanderRange
        )
    }

    /// Where NIF particles are pushed: a quarter turn from `direction`, which rain follows.
    public var particleDirection: SIMD2<Float> {
        SIMD2(-direction.y, direction.x)
    }
}

/// Transition-blended precipitation contribution. WTHR DATA carries a
/// classification, not a separate density scalar, so a settled rain/snow
/// weather contributes 1 and the weather cross-fade supplies intensity.
nonisolated public struct PrecipitationState: Equatable, Sendable {
    public let rainIntensity: Float
    public let snowIntensity: Float

    public static let none = PrecipitationState(rainIntensity: 0, snowIntensity: 0)

    public init(rainIntensity: Float, snowIntensity: Float) {
        self.rainIntensity = simd_clamp(rainIntensity, 0, 1)
        self.snowIntensity = simd_clamp(snowIntensity, 0, 1)
    }

    public init(_ classification: Weather.Precipitation) {
        switch classification {
        case .rainy:
            self.init(rainIntensity: 1, snowIntensity: 0)
        case .snow:
            self.init(rainIntensity: 0, snowIntensity: 1)
        case .none, .pleasant, .cloudy:
            self = .none
        }
    }

    public static func blend(
        _ lhs: PrecipitationState,
        _ rhs: PrecipitationState,
        _ time: Float
    ) -> PrecipitationState {
        let time = simd_clamp(time, 0, 1)
        return PrecipitationState(
            rainIntensity: lhs.rainIntensity * (1 - time) + rhs.rainIntensity * time,
            snowIntensity: lhs.snowIntensity * (1 - time) + rhs.snowIntensity * time
        )
    }
}

/// Fully time-of-day-blended snapshot of one weather (or a transition blend of
/// two), ready to feed FrameUniforms. Sky palette colors drive the sky shader;
/// fog + ambient + directional feed the exterior lit path.
nonisolated public struct ResolvedWeather: Equatable, Sendable {
    public var skyUpper: SIMD3<Float>
    public var skyLower: SIMD3<Float>
    public var horizon: SIMD3<Float>
    public var sun: SIMD3<Float>
    public var sunGlare: SIMD3<Float>
    public var stars: SIMD3<Float>
    public var fogNearColor: SIMD3<Float>
    public var fogFarColor: SIMD3<Float>
    public var fogNearDistance: Float
    public var fogFarDistance: Float
    public var fogPower: Float
    public var fogMaximum: Float
    public var fogEnabled: Bool
    public var sunlightColor: SIMD3<Float>
    public var ambientColor: SIMD3<Float>
    public var directionalAmbient: DirectionalAmbientColors
    public var wind: WindState
    public var precipitation: PrecipitationState
    /// Both weathers' layers during a transition, each faded by its weight.
    public var clouds: [ResolvedCloudLayer] = []
    /// Texture units per second for each cloud layer index, blended through a transition.
    public var cloudVelocities: [SIMD2<Float>] = []
    /// `NAM0` index 16, "Moon Glare": the colour each moon's texture is added in. White
    /// when the weather has no such colour, so its moons still show.
    public var moonGlare: SIMD3<Float> = SIMD3(repeating: 1)
    /// `NAM0` index 14: multiplies the water's shallow, deep, and reflection colours.
    /// White for a weather below form version 36 or without the colour.
    public var waterMultiplier: SIMD3<Float> = SIMD3(repeating: 1)
    /// `NAM0` index 9: the directional colour of effect-lit shapes, in place of sunlight.
    public var effectLighting: SIMD3<Float> = .zero

    /// Resolves one weather at `hour` under `timing`. Missing NAM0/FNAM/DALC
    /// fields resolve to zero/disabled rather than throwing (mod-quirk rule).
    public static func resolve(
        _ weather: Weather, hour: Float, timing: Climate.Timing?,
        cloudSpeedMax: Float = SkySettings.vanilla.weatherCloudSpeedMax
    ) -> ResolvedWeather {
        let weights = TimeOfDayWeights(hour: hour, timing: timing)
        func color(_ component: Weather.Component) -> SIMD3<Float> {
            guard let layer = weather.colors(for: component) else { return .zero }
            return weights.blend(layer.sunrise, layer.day, layer.sunset, layer.night)
        }
        let fog = Self.resolveFog(weather.fog, weights: weights)
        var resolved = ResolvedWeather(
            skyUpper: color(.skyUpper),
            skyLower: color(.skyLower),
            horizon: color(.horizon),
            sun: color(.sun),
            sunGlare: color(.sunGlare),
            stars: color(.stars),
            fogNearColor: color(.fogNear),
            fogFarColor: color(.fogFar),
            fogNearDistance: fog.near,
            fogFarDistance: fog.far,
            fogPower: fog.power,
            fogMaximum: fog.maximum,
            fogEnabled: fog.enabled,
            sunlightColor: color(.sunlight),
            ambientColor: color(.ambient),
            directionalAmbient: Self.resolveDirectional(
                weather.directionalAmbient,
                weights: weights
            ),
            wind: WindState.from(weather.data),
            precipitation: PrecipitationState(weather.data?.precipitation ?? .none),
            clouds: ResolvedCloudLayer.layers(of: weather.sky, weights: weights),
            cloudVelocities: ResolvedCloudLayer.velocities(
                of: weather.sky, speedMax: cloudSpeedMax
            )
        )
        if weather.colors(for: .moonGlare) != nil {
            resolved.moonGlare = color(.moonGlare)
        }
        resolved.effectLighting = color(.effectLighting)
        if weather.formVersion >= 36, weather.colors(for: .waterMultiplier) != nil {
            resolved.waterMultiplier = color(.waterMultiplier)
        }
        return resolved
    }

    public static func blend(
        _ lhs: ResolvedWeather, _ rhs: ResolvedWeather, _ time: Float
    ) -> ResolvedWeather {
        let time = simd_clamp(time, 0, 1)
        func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
            simd_mix(a, b, SIMD3(repeating: time))
        }
        func lerp(_ a: Float, _ b: Float) -> Float {
            a * (1 - time) + b * time
        }
        var blended = ResolvedWeather(
            skyUpper: mix(lhs.skyUpper, rhs.skyUpper),
            skyLower: mix(lhs.skyLower, rhs.skyLower),
            horizon: mix(lhs.horizon, rhs.horizon),
            sun: mix(lhs.sun, rhs.sun),
            sunGlare: mix(lhs.sunGlare, rhs.sunGlare),
            stars: mix(lhs.stars, rhs.stars),
            fogNearColor: mix(lhs.fogNearColor, rhs.fogNearColor),
            fogFarColor: mix(lhs.fogFarColor, rhs.fogFarColor),
            fogNearDistance: lerp(lhs.fogNearDistance, rhs.fogNearDistance),
            fogFarDistance: lerp(lhs.fogFarDistance, rhs.fogFarDistance),
            fogPower: lerp(lhs.fogPower, rhs.fogPower),
            fogMaximum: lerp(lhs.fogMaximum, rhs.fogMaximum),
            fogEnabled: lhs.fogEnabled || rhs.fogEnabled,
            sunlightColor: mix(lhs.sunlightColor, rhs.sunlightColor),
            ambientColor: mix(lhs.ambientColor, rhs.ambientColor),
            directionalAmbient: Self.blendDirectional(
                lhs.directionalAmbient, rhs.directionalAmbient, time
            ),
            wind: WindState.blend(lhs.wind, rhs.wind, time),
            precipitation: PrecipitationState.blend(
                lhs.precipitation, rhs.precipitation, time
            ),
            clouds: ResolvedCloudLayer.blend(lhs.clouds, rhs.clouds, time),
            cloudVelocities: Self.blendCloudVelocities(
                lhs.cloudVelocities, rhs.cloudVelocities, time
            )
        )
        blended.moonGlare = mix(lhs.moonGlare, rhs.moonGlare)
        blended.waterMultiplier = mix(lhs.waterMultiplier, rhs.waterMultiplier)
        blended.effectLighting = mix(lhs.effectLighting, rhs.effectLighting)
        return blended
    }

    /// A layer index one weather lacks counts as still.
    private static func blendCloudVelocities(
        _ lhs: [SIMD2<Float>], _ rhs: [SIMD2<Float>], _ time: Float
    ) -> [SIMD2<Float>] {
        (0 ..< max(lhs.count, rhs.count)).map { layer in
            simd_mix(
                lhs.indices.contains(layer) ? lhs[layer] : .zero,
                rhs.indices.contains(layer) ? rhs[layer] : .zero,
                SIMD2(repeating: time)
            )
        }
    }

    /// The dome colours as the game's sky shader draws them: times the scene scale, plus
    /// the image space sky scale lift. The dome blends its three colours, so this holds for
    /// every point of it.
    public func liftingSky(scale: Float, lift: Float) -> ResolvedWeather {
        var result = self
        result.skyUpper = skyUpper * scale + lift
        result.skyLower = skyLower * scale + lift
        result.horizon = horizon * scale + lift
        return result
    }

    /// Day/night-blended fog scalars.
    private struct FogScalars {
        let near: Float
        let far: Float
        let power: Float
        let maximum: Float
        let enabled: Bool
    }

    private static func resolveFog(
        _ fog: Weather.FogDistances?, weights: TimeOfDayWeights
    ) -> FogScalars {
        guard let fog
        else { return FogScalars(near: 0, far: 1, power: 1, maximum: 0, enabled: false) }
        let daylight = weights.daylight
        func mix(_ night: Float, _ day: Float) -> Float {
            night * (1 - daylight) + day * daylight
        }
        let near = mix(fog.nightNear, fog.dayNear)
        let far = mix(fog.nightFar, fog.dayFar)
        let power = max(0.01, mix(fog.nightPow ?? 1, fog.dayPow ?? 1))
        // FNAM max <= 0 means "no cap"; treat as fully opaque at the far plane.
        let rawMax = mix(fog.nightMax ?? 1, fog.dayMax ?? 1)
        let maximum = rawMax > 0 ? simd_clamp(rawMax, 0, 1) : 1
        return FogScalars(
            near: near,
            far: far,
            power: power,
            maximum: maximum,
            enabled: far > near && far > 0
        )
    }

    private static func resolveDirectional(
        _ keyframes: Weather.DirectionalAmbientKeyframes?,
        weights: TimeOfDayWeights
    ) -> DirectionalAmbientColors {
        guard let keyframes else { return .black }
        func axis(_ pick: (Weather.DirectionalAmbient) -> SIMD3<Float>) -> SIMD3<Float> {
            weights.blend(
                pick(keyframes.sunrise), pick(keyframes.day),
                pick(keyframes.sunset), pick(keyframes.night)
            )
        }
        return DirectionalAmbientColors(
            positiveX: axis { $0.colors.positiveX },
            negativeX: axis { $0.colors.negativeX },
            positiveY: axis { $0.colors.positiveY },
            negativeY: axis { $0.colors.negativeY },
            positiveZ: axis { $0.colors.positiveZ },
            negativeZ: axis { $0.colors.negativeZ }
        )
    }

    private static func blendDirectional(
        _ lhs: DirectionalAmbientColors,
        _ rhs: DirectionalAmbientColors,
        _ time: Float
    ) -> DirectionalAmbientColors {
        func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
            simd_mix(a, b, SIMD3(repeating: time))
        }
        return DirectionalAmbientColors(
            positiveX: mix(lhs.positiveX, rhs.positiveX),
            negativeX: mix(lhs.negativeX, rhs.negativeX),
            positiveY: mix(lhs.positiveY, rhs.positiveY),
            negativeY: mix(lhs.negativeY, rhs.negativeY),
            positiveZ: mix(lhs.positiveZ, rhs.positiveZ),
            negativeZ: mix(lhs.negativeZ, rhs.negativeZ)
        )
    }
}
