// Weather sounds, thunder, and the lightning flash
// (docs/skyrim/sky/weather-events.md#weather-sounds,
// docs/skyrim/sky/weather-events.md#thunder-and-lightning).

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

/// One weather's side of the sound mix: its `SNAM` list and `DATA`.
nonisolated public struct WeatherSoundSide: Equatable, Sendable {
    public var sounds: [WeatherSound]
    public var data: Weather.WeatherData?

    public init(sounds: [WeatherSound], data: Weather.WeatherData?) {
        self.sounds = sounds
        self.data = data
    }

    public init(_ weather: Weather) {
        self.init(sounds: weather.sky.sounds, data: weather.data)
    }
}

/// One weather sound at its volume this frame.
nonisolated public struct WeatherSoundLevel: Equatable, Sendable {
    public let sound: FormID
    public let isThunder: Bool
    public var volume: Float
    /// `DATA` byte 10 of the weather that lists a thunder entry.
    public var thunderFrequency: UInt8

    public init(sound: FormID, isThunder: Bool, volume: Float, thunderFrequency: UInt8 = 0) {
        self.sound = sound
        self.isThunder = isThunder
        self.volume = volume
        self.thunderFrequency = thunderFrequency
    }
}

nonisolated public enum WeatherSoundMix {
    public static let precipitationType: UInt32 = 1
    public static let thunderType: UInt32 = 3

    /// The volumes of both weathers' sounds at `progress`. A sound both list takes the
    /// louder share; precipitation sounds drop when precipitation is off.
    public static func levels(
        new: WeatherSoundSide?, old: WeatherSoundSide?, progress: Float,
        precipitationOn: Bool = true
    ) -> [WeatherSoundLevel] {
        var levels: [WeatherSoundLevel] = []
        var index: [FormID: Int] = [:]
        let sides = [(new, true), (old, false)]
        for (side, isNew) in sides {
            guard let side else { continue }
            for entry in side.sounds {
                guard let sound = entry.sound, !sound.isNull else { continue }
                if entry.type == precipitationType, !precipitationOn { continue }
                var level = WeatherSoundLevel(
                    sound: sound, isThunder: entry.type == thunderType,
                    volume: volume(
                        of: entry.type, data: side.data, progress: progress, isNew: isNew
                    )
                )
                level.thunderFrequency = side.data?.thunderFrequency ?? 0
                if let existing = index[sound] {
                    levels[existing].volume = max(levels[existing].volume, level.volume)
                } else {
                    index[sound] = levels.count
                    levels.append(level)
                }
            }
        }
        return levels
    }

    static func volume(
        of type: UInt32, data: Weather.WeatherData?, progress: Float, isNew: Bool
    ) -> Float {
        guard type == precipitationType || type == thunderType else {
            return isNew ? progress : 1 - progress
        }
        // DATA bytes over 255.25, read here from the values already over 255.
        let scale: Float = 255 / 255.25
        let thunder = type == thunderType
        if isNew {
            let begin = (thunder ? data?.thunderBeginFadeIn : data?.precipitationBeginFadeIn) ?? 0
            let fadeBegin = begin * scale
            guard progress >= fadeBegin else { return 0 }
            return fadeBegin >= 1 ? 1 : (progress - fadeBegin) / (1 - fadeBegin)
        }
        let end = (thunder ? data?.thunderEndFadeOut : data?.precipitationEndFadeOut) ?? 0
        let fadeEnd = end * scale + 0.001
        return progress < fadeEnd ? 1 - progress / fadeEnd : 0
    }
}

/// Rolls each thunder entry on its own, every 30 ms of real time, while its sound is quiet.
nonisolated public struct ThunderRoller: Equatable, Sendable {
    public static let rollSeconds: Float = 0.03
    /// A strike plays only above this volume.
    public static let audibleVolume: Float = 0.0001

    var random: SplitMix64
    var sinceRoll: Float = 0

    public init(seed: UInt64) {
        random = SplitMix64(seed: seed)
    }

    /// The thunder entries that strike in `seconds`. `playing` holds those still sounding.
    public mutating func advance(
        seconds: Float, levels: [WeatherSoundLevel], playing: Set<FormID>
    ) -> [WeatherSoundLevel] {
        sinceRoll += max(0, seconds)
        let thunder = levels.filter(\.isThunder)
        var strikes: [WeatherSoundLevel] = []
        while sinceRoll >= Self.rollSeconds {
            sinceRoll -= Self.rollSeconds
            for entry in thunder
                where !playing.contains(entry.sound) && !strikes.contains(where: {
                    $0.sound == entry.sound
                })
            {
                // A byte 10 of 0 would divide by zero in the game; it never strikes here.
                let odds = UInt64(entry.thunderFrequency) * UInt64(thunder.count)
                guard odds > 0, random.next(upperBound: odds) == 0 else { continue }
                if entry.volume > Self.audibleVolume {
                    strikes.append(entry)
                }
            }
        }
        return strikes
    }
}

/// The lightning flash: 1 on a strike, falling straight to 0 over 0.25 s.
nonisolated public struct LightningFlash: Equatable, Sendable {
    /// `fWeatherFlashDuration`.
    public static let duration: Float = 0.25
    /// `fWeatherFlashDirectional` and `fWeatherFlashAmbient`.
    public static let directional: Float = 1
    public static let ambient: Float = 0.3

    public private(set) var strength: Float = 0
    var elapsed: Float = 0

    public init() {}

    public mutating func strike() {
        strength = 1
        elapsed = 0
    }

    public mutating func advance(seconds: Float) {
        guard strength > 0 else { return }
        elapsed += max(0, seconds)
        strength = max(0, 1 - elapsed / Self.duration)
    }

    public mutating func reset() {
        self = LightningFlash()
    }

    /// Adds the grey `min(k × flash, 1)` to each channel, then clamps each to the
    /// lightning colour while the flash shows.
    public func lit(_ colour: SIMD3<Float>, factor k: Float, cap: SIMD3<Float>) -> SIMD3<Float> {
        let amount = min(k * strength, 1)
        guard amount > 0 else { return colour }
        return simd_clamp(colour + amount, .zero, cap)
    }
}

/// The session's weather sound state between frames.
nonisolated public struct WeatherAudioState: Equatable, Sendable {
    public var levels: [WeatherSoundLevel] = []
    public var thunder = ThunderRoller(seed: 0x74_6875_6E64_6572)
    public var flash = LightningFlash()
    public var strikes = 0
    public var lastStrike: FormID?
    /// The sky mode the sounds last played in; a change restarts them.
    public var skyMode: String?

    public init() {}
}

/// Which weather `NNAM` effects show at transition `progress`, in the full sky only: the
/// new one from its `DATA` byte 15 / 255, the old one until its byte 16 / 255
/// (docs/skyrim/sky/weather-events.md#weather-visual-effect).
nonisolated public enum WeatherEffectPlan {
    public static func wanted(
        new: Weather?, old: Weather?, progress: Float, fullSky: Bool
    ) -> [FormID] {
        wanted(
            new: new.map { ($0.sky.visualEffect, $0.data?.visualEffectBegin ?? 0) },
            old: old.map { ($0.sky.visualEffect, $0.data?.visualEffectEnd ?? 0) },
            progress: progress, fullSky: fullSky
        )
    }

    /// `new` is the effect with its start share, `old` the effect with its stop share.
    public static func wanted(
        new: (effect: FormID?, begin: Float)?, old: (effect: FormID?, end: Float)?,
        progress: Float, fullSky: Bool
    ) -> [FormID] {
        guard fullSky else { return [] }
        var wanted: [FormID] = []
        if let new, let effect = new.effect, !effect.isNull, progress >= new.begin {
            wanted.append(effect)
        }
        if
            let old, let effect = old.effect, !effect.isNull, !wanted.contains(effect),
            progress < old.end
        {
            wanted.append(effect)
        }
        return wanted
    }
}
