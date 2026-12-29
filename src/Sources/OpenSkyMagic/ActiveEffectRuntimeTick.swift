// Ticking active effects: the fixed-step advance, payouts, and expiry.
// See docs/skyrim/magic/active-effects.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyMagicInterface

extension ActiveEffectRuntime {
    /// Whether the held value starts at zero and grows on each tick.
    func grows(_ application: MagicEffectApplication) -> Bool {
        application.rule == .accumulate && !application.mode.isConstant
            && buildsOverTime(application.effect)
    }

    /// An Accumulate Magnitude effect without `MGEF` bit 30, applied in one step.
    func appliesAtOnce(_ application: MagicEffectApplication) -> Bool {
        application.rule == .accumulate && !application.mode.isConstant
            && !buildsOverTime(application.effect)
    }

    /// Whether `doomed` holds the actor's last ward.
    func endsLastWard(_ doomed: [ActiveEffect], on holder: ActorValueHolder) -> Bool {
        doomed.contains { isWard($0) }
            && wardCap(of: holder, excluding: Set(doomed.map(\.sequence))) == 0
    }

    /// When the last ward ends, the damage left on Ward Power is cleared.
    func clearWardPowerDamage(on holder: ActorValueHolder) {
        values.restore(
            at: WardPower.actorValue, by: .greatestFiniteMagnitude, on: holder
        )
    }

    // MARK: - Ticking

    /// Advances every effect on `holders` one fixed step, in `ReferenceKey` order.
    /// Returns how many expired.
    @discardableResult
    public mutating func step(over holders: [ActorValueHolder]) -> Int {
        tick(over: holders, seconds: Float(Self.fixedStepSeconds))
    }

    /// Runs whole fixed steps from a wall delta, capped at `maximumStepsPerAdvance`; the
    /// rest carries in `accumulator`. Zero runs nothing (the menu pause). Returns the count.
    @discardableResult
    public mutating func advance(
        delta: Float,
        accumulator: inout Double,
        over holders: [ActorValueHolder]
    ) -> Int {
        guard delta.isFinite, delta > 0 else { return 0 }
        accumulator += Double(delta)
        var steps = 0
        while accumulator >= Self.fixedStepSeconds, steps < Self.maximumStepsPerAdvance {
            accumulator -= Self.fixedStepSeconds
            step(over: holders)
            steps += 1
        }
        accumulator = min(
            accumulator,
            Self.fixedStepSeconds * Double(Self.maximumStepsPerAdvance)
        )
        return steps
    }

    /// Passes `seconds` at once in one-second ticks, for the time a rest skips. UESP
    /// "Skyrim:Time": waiting or sleeping "will count against any timed magical effects".
    @discardableResult
    public mutating func elapse(seconds: Double, over holders: [ActorValueHolder]) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        var left = seconds
        var expired = 0
        while left > 0 {
            let chunk = min(left, 1)
            expired += tick(over: holders, seconds: Float(chunk))
            left -= chunk
        }
        return expired
    }

    // MARK: - Private

    /// One tick of `seconds` over every holder, in `ReferenceKey` order.
    private mutating func tick(over holders: [ActorValueHolder], seconds: Float) -> Int {
        guard seconds > 0 else { return 0 }
        var expiredCount = 0
        for holder in holderOrder.sorted(holders, by: \.key) {
            let state = state(of: holder)
            guard !state.isEmpty else { continue }
            let waiting = outrankedPeaks(in: state)
            let abandoned = abandoned(in: state, on: holder)
            var advanced: [ActiveEffect] = []
            advanced.reserveCapacity(state.effects.count)
            var due: Set<UInt64> = []
            for effect in state.effects where !abandoned.contains(effect.sequence) {
                let moved = effect.advanced(by: seconds)
                if moved.passedSecond(since: effect) {
                    due.insert(effect.sequence)
                }
                guard !moved.isSuspended, !waiting.contains(moved.sequence) else {
                    advanced.append(moved)
                    continue
                }
                pay(moved, share: moved.payout(since: effect, over: seconds), on: holder)
                advanced.append(accumulate(moved, on: holder, seconds: seconds))
            }
            var updated = state.replacing(advanced)
            let expired = updated.expired + updated.effects
                .filter { abandoned.contains($0.sequence) }
            if !expired.isEmpty {
                release(expired, on: holder)
                updated = updated.removing(sequences: Set(expired.map(\.sequence)))
                tally.noteExpired(expired.count)
                expiredCount += expired.count
            }
            write(updated, for: holder)
            if !expired.isEmpty {
                settlePeaks(on: holder)
            }
            if !due.isEmpty {
                recheckConditions(on: holder) { due.contains($0.sequence) }
            }
        }
        advanceConditionClock(by: seconds, over: holders)
        return expiredCount
    }

    /// Pays `share` of each magnitude of an effect that pays over time.
    private mutating func pay(_ effect: ActiveEffect, share: Float, on holder: ActorValueHolder) {
        guard share != 0 else { return }
        let absorbs = rule(of: effect) == .absorb
        for value in effect.values where ActorValueIdentity.isVanilla(index: value.index) {
            let amount = value.magnitude * share
            guard amount != 0 else { continue }
            if absorbs {
                absorbOverTime(
                    amount,
                    at: value.index,
                    effect.isDetrimental,
                    (effect.caster, holder)
                )
            } else if effect.isDetrimental {
                take(amount, at: value.index, from: holder)
            } else {
                restore(
                    amount, at: value.index, on: holder,
                    from: HealingOrigin(
                        effect: effect.effect, source: effect.source, caster: effect.caster
                    )
                )
            }
        }
    }
}
