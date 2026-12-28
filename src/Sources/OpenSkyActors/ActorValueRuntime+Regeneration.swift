// Regeneration of the three bars, and the pauses that hold it back.
// See docs/skyrim/progression/actor-value-store.md#regeneration.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsESM
public import OpenSkyGameData

extension ActorValueRuntime {
    /// Takes an attack's `cost` off Stamina. When that leaves none, Stamina waits for the
    /// time it needs to regain what was missing, at most `RegenerationDelays.longest`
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
        let regained = gainPerSecond(.stamina, of: holder, situation: situation)
        let seconds = regained > 0
            ? (cost - before) / regained : RegenerationDelays.longest
        delays.pause(.stamina, of: holder.key, for: seconds)
    }

    /// Holds `kind`'s regeneration on `holder` for at least `seconds`.
    public func pauseRegeneration(
        _ kind: ActorValueKind, on holder: ActorValueHolder, for seconds: Float
    ) {
        delays.pause(kind, of: holder.key, for: seconds)
    }

    /// Lets `kind` regenerate again at once.
    func endPause(_ kind: ActorValueKind, on holder: ActorValueHolder) {
        delays.end(kind, of: holder.key)
    }

    /// Any drop of a value pauses it. An actor that regenerates health in combat never
    /// waits for its health.
    func pauseDropped(
        from old: ActorValueState, to new: ActorValueState, on holder: ActorValueHolder
    ) {
        for kind in ActorValueKind.allCases where new.current[kind] < old.current[kind] {
            if kind == .health, combatHealthMultiplier(of: holder) != 0 {
                delays.end(kind, of: holder.key)
            } else {
                delays.pause(kind, of: holder.key, for: regeneration.delay(after: kind))
            }
        }
    }

    /// Seconds before `kind` regenerates again on `holder`.
    public func regenerationPause(_ kind: ActorValueKind, of holder: ActorValueHolder) -> Float {
        delays.seconds(kind, of: holder.key)
    }

    /// Advances regeneration one fixed step for each holder, in `ReferenceKey` order,
    /// adding each gain times the step with no drift. Health at zero does not
    /// regenerate; death decides that. `situation` says what each holder does.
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
            let missing = ActorValueKind.allCases.filter { state.current[$0] < maximums[$0] }
            guard !missing.isEmpty || delays.hasPause(holder.key) else { continue }
            let situation = situation(holder)
            var updated = state.current
            for kind in missing where !delays.isPaused(kind, of: holder.key) {
                if kind == .health, updated.health <= 0 || situation.isBleedingOut {
                    continue
                }
                let gain = gainPerSecond(kind, of: holder, situation: situation)
                updated[kind] = min(maximums[kind], updated[kind] + gain * Float(seconds))
            }
            delays.advance(
                holder.key, by: Float(seconds),
                frozen: stopsMagicka(holder, situation) ? .magicka : nil
            )
            guard updated != state.current else { continue }
            // Keep the override table in the write, or 60 regeneration writes a second
            // would drop a magic effect's temporary modifier.
            persist(ActorValueState(current: updated, overrides: state.overrides), for: holder)
            changed.append(holder)
        }
        return changed
    }

    /// What `holder` regains of `kind` in one second, never below 0. The order of the terms
    /// is the game's.
    func gainPerSecond(
        _ kind: ActorValueKind, of holder: ActorValueHolder, situation: RegenerationSituation
    ) -> Float {
        if kind == .stamina, situation.isSprinting {
            return 0
        }
        if kind == .magicka, stopsMagicka(holder, situation) {
            return 0
        }
        let rate = value(at: ActorValueIdentity.rateIndex(of: kind), on: holder) ?? 0
        var gain = rate > 0 ? countedMaximum(kind, of: holder, situation) * rate / 100 : 0
        if situation.isInCombat {
            gain *= combatMultiplier(kind, of: holder)
        }
        if kind == .health {
            gain = situation.healthPerks(gain)
        }
        gain = scaled(gain, kind, of: holder)
        if kind == .health, situation.isUnkillable, !situation.isInCombat {
            gain += Self.unkillableHealthPerSecond
        }
        return gain.isFinite ? gain : 0
    }

    /// The health an actor on its knees regains in `seconds`, from the `share` of its maximum
    /// that `fBleedoutRate` gives in that time.
    public func bleedoutRefill(
        share: Float, seconds: Float, on holder: ActorValueHolder,
        situation: RegenerationSituation
    ) -> Float {
        var gain = permanentMaximum(of: .health, for: holder) * share
        if situation.isInCombat {
            let combat = combatHealthMultiplier(of: holder)
            gain *= combat == 0 ? Self.bleedoutCombatMult : combat
        }
        gain = scaled(situation.healthPerks(gain), .health, of: holder)
        if situation.isUnkillable, !situation.isInCombat {
            gain += Self.unkillableHealthPerSecond * seconds
        }
        return gain.isFinite ? gain : 0
    }

    /// Built into the game: an essential or protected NPC out of combat.
    private static let unkillableHealthPerSecond: Float = 5
    /// Built into the game: a bleedout in combat when `CombatHealthRegenMult` is 0.
    private static let bleedoutCombatMult: Float = 0.75

    private func scaled(
        _ gain: Float, _ kind: ActorValueKind, of holder: ActorValueHolder
    ) -> Float {
        let index = ActorValueIdentity.rateMultIndex(of: kind)
        return max(0, gain * (value(at: index, on: holder) ?? 100) / 100)
    }

    /// The temporary modifier counts for the player only, and not all of it.
    private func countedMaximum(
        _ kind: ActorValueKind, of holder: ActorValueHolder, _ situation: RegenerationSituation
    ) -> Float {
        guard holder.subject == .player else { return permanentMaximum(of: kind, for: holder) }
        return max(0, maximums(of: holder)[kind] - situation.uncounted(kind))
    }

    private func combatMultiplier(_ kind: ActorValueKind, of holder: ActorValueHolder) -> Float {
        switch kind {
        case .health:
            baseline(of: holder).regeneratesHealthInCombat ? 1 : combatHealthMultiplier(of: holder)
        case .magicka: regeneration.combatMagickaMult
        case .stamina: regeneration.combatStaminaMult
        }
    }

    private func combatHealthMultiplier(of holder: ActorValueHolder) -> Float {
        value(at: ActorValueIdentity.combatHealthRegenIndex, on: holder) ?? 0
    }

    private func stopsMagicka(
        _ holder: ActorValueHolder, _ situation: RegenerationSituation
    ) -> Bool {
        situation.isCasting
            && (holder.subject == .player || !regeneration.npcMagickaDuringCast)
    }
}
