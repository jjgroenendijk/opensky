// The alpha keys of the sequences that the game's "autoplay" behaviour plays by name.

public import OpenSkyFormatsCore

nonisolated extension NIFFile {
    /// nil when one of the two sequences is absent or moves no effect shader's alpha.
    public func autoplayAlpha() throws -> AutoplayAlpha? {
        try AutoplayAlpha(sequences: sequences())
    }
}

nonisolated extension AutoplayAlpha {
    /// Every effect shader takes the keys of the first one, as the mist's two shaders
    /// share theirs.
    init?(sequences: [NIFSequence]) {
        guard
            let play = sequences.first(where: { $0.name == "AutoPlay" })?.effectAlpha,
            let loop = sequences.first(where: { $0.name == "AutoLoop" })?.effectAlpha
        else { return nil }
        self.init(play: play, loop: loop)
    }
}

nonisolated extension NIFKey<Float> {
    /// The key as a material track keeps a single number: in the first part of a vector.
    var inFirstPart: NIFKey<SIMD3<Float>> {
        NIFKey<SIMD3<Float>>(
            time: time, value: SIMD3(value, 0, 0),
            tangents: tangents.map {
                NIFKeyTangents(
                    arriving: SIMD3($0.arriving, 0, 0), leaving: SIMD3($0.leaving, 0, 0)
                )
            }
        )
    }
}

nonisolated extension NIFSequence {
    /// The keys of the first effect shader alpha this sequence moves.
    var effectAlpha: MaterialAnimation.Track? {
        for track in tracks {
            guard
                case let .shaderFloat(variable, keys) = track.channel,
                NIFShaderVariable.effectFloat[variable]?.target == .alpha
            else { continue }
            let straight = NIFKeySampler.straightened(keys.map(\.inFirstPart))
            return MaterialAnimation.Track(
                target: .alpha, clock: timing.clock,
                times: straight.map(\.time), values: straight.map(\.value)
            )
        }
        return nil
    }
}
