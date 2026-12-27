// The particle controllers of several sequences that play at once, as one set.
// See docs/skyrim/animation/object-animation.md#blended-sequences.

import Foundation
import OpenSkyFormatsCore

nonisolated extension ParticleControllerSet {
    /// The controllers `parts` give at `seconds`: each value is the mix of the parts that
    /// key it, held as one key.
    public static func mixed(
        _ parts: [(set: ParticleControllerSet, weight: Float)], at seconds: Float
    ) -> ParticleControllerSet {
        ParticleControllerSet(
            emitters: mixedEmitters(parts, at: seconds),
            modifiers: mixedModifiers(parts, at: seconds),
            visibility: SequenceMix.isOn(parts.compactMap { part in
                part.set.visibility.map { ($0.isVisible(at: seconds), part.weight) }
            }).map { ParticleVisibilityTrack(timing: .still, keys: [.still($0)]) },
            updatesSimulation: parts.contains(where: \.set.updatesSimulation)
        )
    }

    private static func mixedEmitters(
        _ parts: [(set: ParticleControllerSet, weight: Float)], at seconds: Float
    ) -> [ParticleEmitterController] {
        var names: [String?] = []
        for emitter in parts.flatMap(\.set.emitters) where !names.contains(emitter.modifierName) {
            names.append(emitter.modifierName)
        }
        return names.map { name in
            let writers = parts.compactMap { part in
                part.set.emitters.first { $0.modifierName == name }.map { ($0, part.weight) }
            }
            let rate = SequenceMix.mean(writers.compactMap { emitter, weight in
                emitter.keyedRate(at: seconds).map { ($0, weight) }
            }.map { (value: $0.0, weight: $0.1) })
            let isOn = SequenceMix.isOn(writers.map { ($0.0.isOn(at: seconds), $0.1) })
            return ParticleEmitterController(
                modifierName: name, timing: .still, birthRate: rate.map { [.still($0)] } ?? [],
                active: isOn.map { [.still($0)] } ?? []
            )
        }
    }

    private static func mixedModifiers(
        _ parts: [(set: ParticleControllerSet, weight: Float)], at seconds: Float
    ) -> [ParticleModifierController] {
        var mixed: [ParticleModifierController] = []
        for controller in parts.flatMap(\.set.modifiers) {
            let isKnown = mixed.contains { $0.controlsTheSame(as: controller) }
            guard !isKnown else { continue }
            let writers = parts.compactMap { part in
                part.set.modifiers.last { $0.controlsTheSame(as: controller) }
                    .map { ($0, part.weight) }
            }
            let value = SequenceMix.mean(writers.compactMap { writer, weight in
                writer.value(at: seconds).map { (value: $0, weight: weight) }
            })
            let isOn = SequenceMix.isOn(writers.compactMap { writer, weight in
                writer.isActive(at: seconds).map { (value: $0, weight: weight) }
            })
            mixed.append(ParticleModifierController(
                parameter: controller.parameter, modifierName: controller.modifierName,
                timing: .still, floatKeys: value.map { [.still($0)] } ?? [],
                boolKeys: isOn.map { [.still($0)] } ?? []
            ))
        }
        return mixed
    }
}

nonisolated extension ParticleModifierController {
    fileprivate func controlsTheSame(as other: Self) -> Bool {
        parameter == other.parameter && modifierName == other.modifierName
    }
}

nonisolated extension ControllerTiming {
    /// The timing of a value that does not change.
    fileprivate static let still = ControllerTiming(
        cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: 0
    )
}

nonisolated extension NIFKey {
    fileprivate static func still(_ value: Value) -> Self {
        Self(time: 0, value: value)
    }
}
