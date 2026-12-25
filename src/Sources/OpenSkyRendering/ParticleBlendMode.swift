// How a particle system blends with the frame, from its NiAlphaProperty
// (docs/opensky/rendering/particles.md#drawing).

public import OpenSkyFormatsMesh

nonisolated public enum ParticleBlendMode: Equatable, Hashable, Sendable {
    /// Source alpha over destination (SRC_ALPHA / INV_SRC_ALPHA).
    case alpha
    /// Emissive accumulation (SRC_ALPHA / ONE).
    case additive
    /// Full-colour emissive accumulation (ONE / ONE), only of an effect shader record.
    case additiveOne
    /// Destination modulation (DEST_COLOR / ZERO).
    case multiply

    /// The blend adds to the frame, so fog takes the added light away instead.
    var addsLight: Bool {
        self == .additive || self == .additiveOne
    }

    /// Additive blends sum, so their draw order does not change the image.
    var dependsOnOrder: Bool {
        self == .alpha || self == .multiply
    }

    public init(alpha: NIFAlphaProperty?) {
        guard let alpha, alpha.blendEnabled else {
            self = .alpha
            return
        }
        guard alpha.multiplyBlend == nil else {
            self = .multiply
            return
        }
        self.init(blend: NIFBlend(
            source: alpha.sourceBlendMode, destination: alpha.destinationBlendMode
        ))
    }

    public init(blend: NIFBlend) {
        switch (blend.source, blend.destination) {
        case (6, 0), (0, 0), (6, 9): self = .additive
        case (4, 1), (1, 2): self = .multiply
        default: self = .alpha
        }
    }
}
