// The per-second check of a stored effect's entry conditions. A failing check suspends the
// effect: it gives its slot back and pays nothing until the check passes again.
// See docs/skyrim/magic/active-effects.md#conditions.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

extension ActiveEffectRuntime {
    /// How often the entry conditions of a stored effect are checked.
    static let conditionCheckSeconds: Float = 1

    /// Counts `seconds` toward the next check of the constant effects, whose own clock
    /// stands still, and runs it once a second passes.
    mutating func advanceConditionClock(by seconds: Float, over holders: [ActorValueHolder]) {
        conditionClock += seconds
        guard conditionClock + ActiveEffect.secondTolerance >= Self.conditionCheckSeconds
        else { return }
        conditionClock = max(0, conditionClock - Self.conditionCheckSeconds)
        for holder in holders {
            recheckConditions(on: holder) { $0.isConstant }
        }
    }

    /// Suspends every effect on `holder` that `isDue` picks and whose entry conditions now
    /// fail, and resumes every suspended one whose conditions now pass.
    /// - Returns: how many effects changed.
    @discardableResult
    mutating func recheckConditions(
        on holder: ActorValueHolder, where isDue: (ActiveEffect) -> Bool = { _ in true }
    ) -> Int {
        let state = state(of: holder)
        let applying = application
        defer { application = applying }
        var changed: [ActiveEffect] = []
        for effect in state.effects where isDue(effect) {
            guard let list = entryConditions(effect), !list.conditions.isEmpty else { continue }
            application.isDualCast = effect.wasDualCast
            let holds = entryAllows(
                list, of: effects.effect(key: effect.effect)?.effect.data?.archetype, on: holder,
                from: effect.source.conditionTarget(
                    caster: effect.caster, on: holder, isConstant: effect.isConstant
                )
            )
            guard holds == effect.isSuspended else { continue }
            changed.append(holds ? resume(effect, on: holder) : suspend(effect, on: holder))
            tally.noteSuspension(!holds)
        }
        guard !changed.isEmpty else { return 0 }
        write(self.state(of: holder).replacing(changed), for: holder)
        settlePeaks(on: holder)
        return changed.count
    }

    private mutating func suspend(_ effect: ActiveEffect, on holder: ActorValueHolder)
        -> ActiveEffect
    {
        release([effect], on: holder)
        return effect.suspended(true)
    }

    private mutating func resume(_ effect: ActiveEffect, on holder: ActorValueHolder)
        -> ActiveEffect
    {
        var resumed = effect.suspended(false)
        if holdsSlot(effect), rule(of: effect) != .accumulate {
            resumed = resumed.owningModifiers(claim(resumed, on: holder))
        }
        if let action = worldAction(.began, of: resumed, on: holder) {
            worldActions.append(action)
        }
        woken.append((resumed, holder))
        return resumed
    }
}
