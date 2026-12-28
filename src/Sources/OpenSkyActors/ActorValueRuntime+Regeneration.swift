// Regeneration of the three bars, and the pauses that hold it back.
// See docs/skyrim/progression/actor-value-store.md#regeneration.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsESM
public import OpenSkyGameData

extension ActorValueRuntime {
    /// The game's own limit, in seconds, of the pause after an attack that empties Stamina.
    static let longestStaminaPause: Float = 5

    /// Takes an attack's `cost` off Stamina. When that leaves none, Stamina waits for the
    /// time it needs to regain what was missing, at most `longestStaminaPause`
    /// (docs/skyrim/combat/hit-frames.md#stamina).
    public func payAttackStamina(
        _ cost: Float, on holder: ActorValueHolder, situation: RegenerationSituation = .calm
    ) {
        guard cost.isFinite, cost > 0, !(godMode && holder.subject == .player) else { return }
        let before = state(of: holder).current.stamina
        damage(.stamina, by: cost, on: holder)
        guard before <= cost else { return }
        if before == cost {
            delays.end(.stamina, of: holder.key)
            return
        }
        let regained = gainPerSecond(of: holder, situation: situation).stamina
        let seconds = regained > 0 ? (cost - before) / regained : Self.longestStaminaPause
        delays.pause(.stamina, of: holder.key, for: min(seconds, Self.longestStaminaPause))
    }

    /// Holds `kind`'s regeneration on `holder` for at least `seconds`.
    public func pauseRegeneration(
        _ kind: ActorValueKind, on holder: ActorValueHolder, for seconds: Float
    ) {
        delays.pause(kind, of: holder.key, for: seconds)
    }

    /// Seconds before `kind` regenerates again on `holder`.
    public func regenerationPause(_ kind: ActorValueKind, of holder: ActorValueHolder) -> Float {
        delays.seconds(kind, of: holder.key)
    }

    /// Advances regeneration one fixed step for each holder, in `ReferenceKey` order,
    /// adding `maximum * percent / 100 * step` with no drift. Health at zero does not
    /// regenerate; death decides that. `situation` says who fights and who casts.
    /// Returns the holders that changed.
    @discardableResult
    public func stepRegeneration(
        over holders: [ActorValueHolder],
        situation: (ActorValueHolder) -> RegenerationSituation = { _ in .calm }
    ) -> [ActorValueHolder] {
        regenerate(over: holders, seconds: Self.fixedStepSeconds, situation: situation)
    }

    /// Runs whole fixed steps from a wall delta, capped at `maximumStepsPerAdvance`; the
    /// rest carries in the caller's `accumulator`. Zero, negative or non-finite runs
    /// nothing, which is the menu pause. Returns the step count.
    @discardableResult
    public func advance(
        delta: Float,
        accumulator: inout Double,
        over holders: [ActorValueHolder],
        situation: (ActorValueHolder) -> RegenerationSituation = { _ in .calm }
    ) -> Int {
        guard delta.isFinite, delta > 0 else { return 0 }
        accumulator += Double(delta)
        var steps = 0
        while accumulator >= Self.fixedStepSeconds, steps < Self.maximumStepsPerAdvance {
            accumulator -= Self.fixedStepSeconds
            stepRegeneration(over: holders, situation: situation)
            steps += 1
        }
        // After a capped hitch, keep at most one more burst of debt so a long
        // stall cannot spiral into minutes of catch-up.
        accumulator = min(
            accumulator,
            Self.fixedStepSeconds * Double(Self.maximumStepsPerAdvance)
        )
        return steps
    }

    /// One regeneration tick of `seconds` over every holder, in `ReferenceKey`
    /// order.
    private func regenerate(
        over holders: [ActorValueHolder],
        seconds: Double,
        situation: (ActorValueHolder) -> RegenerationSituation
    ) -> [ActorValueHolder] {
        guard seconds > 0 else { return [] }
        var changed: [ActorValueHolder] = []
        for holder in ReferenceKeyOrder.ascending(holders, by: \.key) {
            let state = state(of: holder)
            let maximums = maximums(of: holder)
            let gains = gainPerSecond(of: holder, situation: situation(holder))
            var updated = state.current
            for kind in ActorValueKind.allCases {
                guard gains[kind] > 0, !delays.isPaused(kind, of: holder.key) else { continue }
                if kind == .health, updated.health <= 0 {
                    continue
                }
                updated[kind] = min(maximums[kind], updated[kind] + gains[kind] * Float(seconds))
            }
            delays.advance(holder.key, by: Float(seconds))
            guard updated != state.current else { continue }
            // Keep the override table in the write, or 60 regeneration writes a second
            // would drop a magic effect's temporary modifier.
            persist(ActorValueState(current: updated, overrides: state.overrides), for: holder)
            changed.append(holder)
        }
        return changed
    }

    /// What `holder` regains of each value in one second, 0 for a value that does not
    /// regenerate.
    private func gainPerSecond(
        of holder: ActorValueHolder, situation: RegenerationSituation
    ) -> ActorValues {
        let maximums = maximums(of: holder)
        let percents = baseline(of: holder).regenPercentPerSecond
        let rates = rateMultipliers(of: holder, situation: situation)
        var gains = ActorValues.zero
        for kind in ActorValueKind.allCases {
            let gain = maximums[kind] * (percents[kind] * rates[kind]) / 100
            gains[kind] = gain.isFinite ? max(0, gain) : 0
        }
        return gains
    }

    /// What combat and casting leave of each regeneration rate. The player's health
    /// in combat follows its `Combat Health Regen Multiply` actor value instead of the
    /// NPC setting (UESP "Skyrim:Health", "Passive Regeneration").
    private func rateMultipliers(
        of holder: ActorValueHolder,
        situation: RegenerationSituation
    ) -> ActorValues {
        var rates = ActorValues(repeating: 1)
        let isPlayer = holder.subject == .player
        if situation.isInCombat {
            if isPlayer {
                rates.health = playerCombatHealthMult()
            } else if !baseline(of: holder).regeneratesHealthInCombat {
                rates.health = regeneration.combatHealthMult
            }
            rates.magicka = regeneration.combatMagickaMult
            rates.stamina = regeneration.combatStaminaMult
        }
        if situation.isCasting, isPlayer || !regeneration.npcMagickaDuringCast {
            rates.magicka = 0
        }
        return rates
    }

    private func playerCombatHealthMult() -> Float {
        guard
            let index = ActorValueIdentity.index(named: "Combat Health Regen Multiply"),
            let value = value(at: index, on: .player), value > 0
        else { return RegenerationSettings.playerCombatHealthMult }
        return value
    }
}
