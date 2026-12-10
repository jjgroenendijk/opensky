// One palette as the game plays it: up to three layers at the same time, each picking
// its children at random without an immediate repeat, all fading at FLTV - DNAM and
// ending at FLTV (docs/engine/music.md#palettes).

import Foundation
import OpenSkyFormatsCore

/// A palette's layers and timing, built from its `SNAM`.
nonisolated public struct MusicPalette: Equatable, Sendable {
    public static let maximumLayers = 3

    /// Each layer's children; an empty layer stays silent.
    public let layers: [[PlayableMusicTrack]]
    public let durationSeconds: Float
    /// `DNAM`, cut down to `FLTV`.
    public let fadeOutSeconds: Float

    public init(layers: [[PlayableMusicTrack]], duration: Float?, fadeOut: Float?) {
        self.layers = Array(layers.prefix(Self.maximumLayers))
        let duration = duration.map { $0.isFinite ? max($0, 0) : 0 } ?? 0
        durationSeconds = duration
        fadeOutSeconds = min(max(fadeOut ?? 0, 0), duration)
    }

    /// Splits `SNAM` at each null entry into at most three layers.
    public static func layers<Child>(_ entries: [Child?]) -> [[Child]] {
        var layers: [[Child]] = [[]]
        for entry in entries {
            if let entry {
                layers[layers.count - 1].append(entry)
            } else if layers.count < maximumLayers {
                layers.append([])
            } else {
                break
            }
        }
        return layers
    }
}

nonisolated public struct MusicPaletteRun: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case playing
        /// Every playing child fades out over these seconds; no child starts again.
        case fadeOut(Float)
        case done
    }

    public let palette: MusicPalette
    public private(set) var elapsedSeconds: Float = 0
    public private(set) var stopping = false
    private var lastPicks: [Int?]
    private var generator: SplitMix64

    public init(palette: MusicPalette, seed: UInt64) {
        self.palette = palette
        lastPicks = Array(repeating: nil, count: palette.layers.count)
        generator = SplitMix64(seed: seed)
    }

    /// The next child of `layer`: random, leaving out the last pick when the layer has
    /// more than one child. Nil for an empty layer or once the palette stops.
    public mutating func pick(layer: Int) -> PlayableMusicTrack? {
        guard !stopping, palette.layers.indices.contains(layer) else { return nil }
        let children = palette.layers[layer]
        guard !children.isEmpty else { return nil }
        var choices = Array(children.indices)
        if choices.count > 1, let last = lastPicks[layer] {
            choices.removeAll { $0 == last }
        }
        let index = choices[Int(generator.next(upperBound: UInt64(choices.count)))]
        lastPicks[layer] = index
        return children[index]
    }

    /// Moves the clock on; paused time is not passed in.
    public mutating func advance(by seconds: Float) -> Step {
        elapsedSeconds += max(seconds, 0)
        if elapsedSeconds >= palette.durationSeconds {
            stopping = true
            return .done
        }
        if !stopping, elapsedSeconds >= palette.durationSeconds - palette.fadeOutSeconds {
            stopping = true
            return .fadeOut(palette.fadeOutSeconds)
        }
        return .playing
    }

    /// A stop request: the children fade, but the palette is done only at `FLTV`.
    public mutating func requestStop() -> Float? {
        guard !stopping else { return nil }
        stopping = true
        return palette.fadeOutSeconds
    }
}
