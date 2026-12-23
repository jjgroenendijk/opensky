// One palette as the game plays it: up to three layers at the same time, each picking
// its children at random without an immediate repeat, all fading at FLTV - DNAM and
// ending at FLTV (docs/skyrim/audio/music.md#palettes).

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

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
    /// The child each layer played last, for the palette's next run.
    public private(set) var lastPicks: [Int?]
    /// The layers that have picked, or tried to, in this run.
    private var triedLayers: Set<Int> = []
    private var generator: SplitMix64

    public init(palette: MusicPalette, seed: UInt64, lastPicks: [Int?] = []) {
        self.palette = palette
        self.lastPicks = palette.layers.indices.map {
            lastPicks.indices.contains($0) ? lastPicks[$0] : nil
        }
        generator = SplitMix64(seed: seed)
    }

    /// The next child of `layer`: random among those that pass, without the last one when
    /// the layer has more than one child. Nil when none is left or once the palette stops.
    public mutating func pick(layer: Int, passes: (FormID) -> Bool) -> FormID? {
        guard !stopping, palette.layers.indices.contains(layer) else { return nil }
        let children = palette.layers[layer]
        let isFirstTry = triedLayers.insert(layer).inserted
        let last = children.count > 1 ? lastPicks[layer] : nil
        let choices = children.indices.filter { $0 != last && passes(children[$0]) }
        guard !choices.isEmpty else {
            // An empty start forgets the run before, so the next try can use its child.
            if isFirstTry {
                lastPicks[layer] = nil
            }
            return nil
        }
        let index = choices[Int(generator.next(upperBound: UInt64(choices.count)))]
        lastPicks[layer] = index
        return children[index]
    }

    /// The clock of a palette that gets no updates, such as one below a ducking type.
    public mutating func passTime(_ seconds: Float) {
        elapsedSeconds += max(seconds, 0)
    }

    /// Moves the clock on; paused time is not passed in.
    public mutating func advance(by seconds: Float) -> Step {
        passTime(seconds)
        if !stopping, elapsedSeconds >= palette.durationSeconds - palette.fadeOutSeconds {
            stopping = true
            return .fadeOut(palette.fadeOutSeconds)
        }
        return elapsedSeconds >= palette.durationSeconds ? .done : .playing
    }

    /// A stop request: the children fade, but the palette is done only at `FLTV`.
    public mutating func requestStop() -> Float? {
        guard !stopping else { return nil }
        stopping = true
        return palette.fadeOutSeconds
    }
}
