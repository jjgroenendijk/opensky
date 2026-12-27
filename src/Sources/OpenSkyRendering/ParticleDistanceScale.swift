// What the distance to the camera does to the births of a system with `BSPSysLODModifier`.
// Rules: docs/skyrim/rendering/particle-motion.md#distance.

import OpenSkyFormatsMesh
import simd

nonisolated struct ParticleDistanceScale: Equatable, Sendable {
    private(set) var births: Float = 1
    /// The radius of a new particle.
    private(set) var size: Float = 1

    init() {}

    init(modifiers: [ParticleModifier], detail: Float) {
        for modifier in modifiers {
            guard case let .lod(begin, end, endEmitScale, endSize) = modifier.kind else { continue }
            let past = detail - begin
            let share = end > begin ? simd_clamp(past / (end - begin), 0, 1) : past > 0 ? 1 : 0
            births = simd_mix(1, endEmitScale, share)
            size = simd_mix(1, endSize, share)
        }
    }
}
