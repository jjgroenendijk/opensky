// Emitter controllers for synthetic particle systems, which give no births without one.

@testable public import OpenSkyFormatsMesh

nonisolated extension ParticleControllerSet {
    /// One controller with an even birth rate, for a system with a single emitter.
    public static func steady(births: Float) -> ParticleControllerSet {
        ParticleControllerSet(emitters: [ParticleEmitterController(
            modifierName: nil,
            timing: ControllerTiming(
                cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: 0
            ),
            birthRate: [NIFKey(time: 0, value: births)], active: []
        )])
    }
}
