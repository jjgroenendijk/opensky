// What a beam's stretch does to its particle systems, and where a beam model ends.
// See docs/skyrim/magic/lightning-beams.md#placement.

import simd

nonisolated extension ParticleSystemDefinition {
    /// The system of a beam stretched by `factor`: a bolt's shape grows along its own +Y,
    /// and an emitting system's cylinder emitters grow taller. No node moves.
    public func stretched(by factor: Float) -> Self {
        guard factor.isFinite, factor > 0, factor != 1 else { return self }
        var system = self
        if lightning != nil {
            system.worldTransform = worldTransform * float4x4(diagonal: SIMD4(1, factor, 1, 1))
        }
        system.emitters = emitters.map { emitter in
            guard case let .cylinder(radius, height) = emitter.shape else { return emitter }
            return emitter.replacingShape(.cylinder(radius: radius, height: height * factor))
        }
        return system
    }
}

nonisolated extension NIFEffectScene {
    /// The Y of the first `BeamEnd` node in the model, nil for a model without one.
    public var beamEndY: Float? {
        node(named: "BeamEnd").map { modelTransform(of: $0, local: restTransform(of:)).columns.3.y }
    }
}
