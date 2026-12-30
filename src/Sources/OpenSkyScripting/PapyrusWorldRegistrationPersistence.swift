// The registrations of the scripts, to and from a save
// (docs/skyrim/scripting/papyrus-registrations.md#what-a-save-keeps).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusWorldRuntime {
    /// Every registration but the update timers `timerStates()` gives. The line of sight
    /// entries come in the order their list goes round.
    func savedRegistrations() -> [PapyrusSavedRegistration] {
        let sight = lineOfSight.entriesInTurn.map { entry in
            (entry.instance, PapyrusSavedRegistration.Kind.lineOfSight(
                viewer: entry.pair.viewer, target: entry.pair.target,
                mode: entry.mode, sees: entry.sees
            ))
        }
        let effectScripts = Set(instancesByKey.keys.filter { $0.effectRun != nil })
        let timers = updateTimers.states(for: effectScripts, stepSeconds: fixedStepSeconds).map {
            ($0.key, PapyrusSavedRegistration.Kind.timer(
                $0.slot, interval: $0.interval, remaining: $0.remaining
            ))
        }
        let all = sleepListeners.sorted().map { ($0, PapyrusSavedRegistration.Kind.sleep) }
            + trackedStatListeners.sorted().map { ($0, .trackedStats) }
            + sight + animationRegistrations() + timers
        return all.compactMap { savedRegistration(of: $0.0, $0.1) }
    }

    private func animationRegistrations(
    ) -> [(PapyrusInstanceKey, PapyrusSavedRegistration.Kind)] {
        var saved: [(PapyrusInstanceKey, PapyrusSavedRegistration.Kind)] = []
        for (sender, names) in animationEventListeners.sorted(by: { $0.key < $1.key }) {
            for (folded, listeners) in names.sorted(by: { $0.key < $1.key }) {
                let name = animationEventSpellings[folded] ?? folded
                saved += listeners.sorted().map {
                    ($0, PapyrusSavedRegistration.Kind.animationEvent(sender: sender, name: name))
                }
            }
        }
        return saved
    }

    /// Nil for a script that is gone, and for one of an effect that has ended.
    private func savedRegistration(
        of key: PapyrusInstanceKey, _ kind: PapyrusSavedRegistration.Kind
    ) -> PapyrusSavedRegistration? {
        let effect = effectScripts.runsByInstance[key]?.last?.sequence
        guard instancesByKey[key] != nil, key.effectRun == nil || effect != nil else { return nil }
        return PapyrusSavedRegistration(
            target: key.reference, effect: effect, script: key.scriptName, kind: kind
        )
    }

    /// The scripts of an effect attach later, so their registrations wait for them.
    func restore(registrations: [PapyrusSavedRegistration]) {
        for saved in registrations {
            if let effect = saved.effect {
                let held = PapyrusHeldEffectScripts.Key(
                    effect: PapyrusActiveEffectID(target: saved.target, sequence: effect),
                    script: saved.script
                )
                heldEffectScripts.registrations[held, default: []].append(saved.kind)
                continue
            }
            let key = PapyrusInstanceKey(reference: saved.target, scriptName: saved.script)
            if instancesByKey[key] == nil {
                skips.note(.unknownSaveRegistration)
            } else {
                register(key, for: saved.kind)
            }
        }
    }

    func register(_ key: PapyrusInstanceKey, for kind: PapyrusSavedRegistration.Kind) {
        switch kind {
        case .sleep:
            sleepListeners.insert(key)
        case .trackedStats:
            trackedStatListeners.insert(key)
        case let .lineOfSight(viewer, target, mode, sees):
            lineOfSight.restore(LineOfSightWatch.Entry(
                instance: key, pair: LineOfSightWatch.Pair(viewer: viewer, target: target),
                mode: mode, sees: sees
            ))
        case let .animationEvent(sender, name):
            scriptEvents.addAnimationListener(key, sender: sender, name: name)
        case let .timer(slot, interval, remaining):
            updateTimers.restore(key: key, slot: slot, interval: interval, remaining: remaining)
        }
    }
}
