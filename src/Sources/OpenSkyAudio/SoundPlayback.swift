// What one play of a sound descriptor takes from its `BNAM`: its rate, its level, and how
// soon its file loads. Rules: docs/skyrim/audio/sound-mix.md#pitch-and-level-of-one-play and
// docs/skyrim/formats/sound.md#sndr.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData

/// How soon a sound file loads. A lower descriptor priority is more important.
nonisolated public enum SoundLoadRank: Equatable, Sendable {
    case atOnce
    case background
    /// After every other sound, and the file is not kept.
    case backgroundNotKept

    public init(priority: Int) {
        self = switch priority {
        case ...64: .atOnce
        case ...128: .background
        default: .backgroundNotKept
        }
    }

    var assetPriority: AssetLoadPriority {
        switch self {
        case .atOnce: .needed
        case .background: .background
        case .backgroundNotKept: .prefetch
        }
    }
}

/// One play of a descriptor. The random parts are drawn once, so a loop keeps them.
nonisolated public struct SoundPlayback: Equatable, Sendable {
    static let maximumRate: Float = 2
    static let quietestDecibels: Float = -100

    public let path: String
    /// The plain ratio the file plays at: 1.1 is 10% faster and higher.
    public let rate: Float
    /// The static attenuation and the random part, as a gain.
    public let gain: Float
    public let loadRank: SoundLoadRank

    /// `pitch` is the multiplier of the sound's category and its parents.
    init(
        path: String, parameters: SoundDescriptor.Parameters?, pitch: Float,
        random: inout SplitMix64
    ) {
        self.path = path
        rate = Self.rate(parameters, pitch: pitch, random: &random)
        gain = Self.gain(parameters, random: &random)
        loadRank = parameters.map { SoundLoadRank(priority: $0.priority) } ?? .atOnce
    }

    private static func rate(
        _ parameters: SoundDescriptor.Parameters?, pitch: Float, random: inout SplitMix64
    ) -> Float {
        var rate: Float = 1
        if let parameters {
            let shifted = 1 + Float(parameters.frequencyShiftPercent) / 100
            let spread = Float(parameters.frequencyVariancePercent) / 100
            rate = min(max(shifted, 0.1), maximumRate) + spread * (random.unitFloat() * 2 - 1)
        }
        return min(rate * pitch, maximumRate)
    }

    /// The random part has steps of 0.01 dB and stays below the variance.
    private static func gain(
        _ parameters: SoundDescriptor.Parameters?, random: inout SplitMix64
    ) -> Float {
        guard let parameters else { return 1 }
        let steps = UInt64(max(parameters.decibelVariance, 0)) * 100
        let quieter = Float(random.next(upperBound: steps)) / 100
        let decibels = max(
            -(parameters.staticAttenuationDecibels + quieter), quietestDecibels
        )
        return pow(10, decibels / 20)
    }
}

extension WorldAudioEngine {
    /// Draws the next play of `sound`; nil for a descriptor without files.
    public func nextPlay(of sound: ResolvedSound) -> SoundPlayback? {
        filePicker.path(for: sound).map { path in
            SoundPlayback(
                path: path, parameters: sound.descriptor.parameters,
                pitch: soundMix?.pitchMultiplier(of: sound.descriptor.category) ?? 1,
                random: &playRandom
            )
        }
    }
}

extension AudioPlayRequest {
    /// Takes the rate of `play`, and its level on top of the gain asked for.
    nonisolated public mutating func apply(_ play: SoundPlayback) {
        rate = play.rate
        gain *= play.gain
    }
}
