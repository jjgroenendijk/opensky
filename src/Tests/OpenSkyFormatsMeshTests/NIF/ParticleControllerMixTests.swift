// Sequences that play at once share each particle value by weight
// (docs/skyrim/animation/object-animation.md#blended-sequences).

import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct ParticleControllerMixTests {
    private static let timing = ControllerTiming(
        cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: 1
    )

    private static func set(life: Float, isOn: Bool, speed: Float? = nil) -> ParticleControllerSet {
        var modifiers = [
            ParticleModifierController(
                parameter: .lifeSpan, modifierName: "Emitter", timing: timing,
                floatKeys: [NIFKey(time: 0, value: life)]
            ),
            ParticleModifierController(
                parameter: .active, modifierName: "Emitter", timing: timing,
                boolKeys: [NIFKey(time: 0, value: isOn)]
            )
        ]
        if let speed {
            modifiers.append(ParticleModifierController(
                parameter: .emitterSpeed, modifierName: "Emitter", timing: timing,
                floatKeys: [NIFKey(time: 0, value: speed)]
            ))
        }
        return ParticleControllerSet(
            emitters: [ParticleEmitterController(
                modifierName: "Emitter", timing: timing,
                birthRate: [NIFKey(time: 0, value: 10)], active: [NIFKey(time: 0, value: isOn)]
            )],
            modifiers: modifiers,
            visibility: ParticleVisibilityTrack(
                timing: timing, keys: [NIFKey(time: 0, value: isOn)]
            )
        )
    }

    private static func value(
        _ parameter: ParticleModifierController.Parameter, in set: ParticleControllerSet
    ) -> Float? {
        set.modifiers.first { $0.parameter == parameter }?.value(at: 5)
    }

    @Test func valuesAreWeightedMeansAndALoneWriterIsFull() throws {
        let mixed = ParticleControllerSet.mixed(
            [
                (Self.set(life: 0.2, isOn: true, speed: 900), 0.25),
                (Self.set(life: 0.6, isOn: true), 0.75)
            ],
            at: 0
        )
        #expect(try abs(#require(Self.value(.lifeSpan, in: mixed)) - 0.5) < 0.0001)
        #expect(Self.value(.emitterSpeed, in: mixed) == 900)
        #expect(mixed.emitters.map { $0.birthRate(at: 0) } == [10])
    }

    @Test(arguments: [(Float(0.5), true), (0.4, false)])
    func aSwitchIsOnFromAHalf(weight: Float, isOn: Bool) {
        let mixed = ParticleControllerSet.mixed(
            [
                (Self.set(life: 1, isOn: true), weight),
                (Self.set(life: 1, isOn: false), 1 - weight)
            ],
            at: 0
        )
        #expect(mixed.visibility?.isVisible(at: 0) == isOn)
        #expect(mixed.modifiers.first { $0.parameter == .active }?.isActive(at: 0) == isOn)
        #expect(mixed.emitters.first?.birthRate(at: 0) == (isOn ? 10 : 0))
    }

    @Test func noWeightAtAllWritesNothing() {
        let set = Self.set(life: 1, isOn: true)
        let mixed = ParticleControllerSet.mixed([(set, 0), (set, 0)], at: 0)
        #expect(Self.value(.lifeSpan, in: mixed) == nil)
        #expect(SequenceMix.shares([0]) == [1])
        #expect(SequenceMix.mean([]) == nil)
    }
}
