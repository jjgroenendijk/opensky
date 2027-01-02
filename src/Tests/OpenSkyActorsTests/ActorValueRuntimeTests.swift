// Actor-value runtime: clamping, damage and restore, and fixed-step
// regeneration. The runtime knows nothing about records, so these tests use a
// bare `WorldStateStore` and the fallback baseline resolver.

import Foundation
@testable import OpenSkyActors
@testable import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ActorValueRuntimeTests {
    private let actorKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_3BAC)

    private func runtime(
        maximums: ActorValues = ActorValues(health: 100, magicka: 80, stamina: 60),
        regen: ActorValues = .zero,
        regeneration: RegenerationSettings = .vanilla
    ) -> (ActorValueRuntime, WorldStateStore) {
        let store = WorldStateStore()
        let baselines = ActorValueBaselineResolver(
            fallback: ActorValueBaseline(maximums: maximums, regenPercentPerSecond: regen)
        )
        return (
            ActorValueRuntime(store: store, baselines: baselines, regeneration: regeneration),
            store
        )
    }

    private func holder() -> ActorValueHolder {
        ActorValueHolder(key: actorKey, subject: .actor(base: FormID(0x0001_3BAC)))
    }

    // MARK: - Baseline

    /// An untouched actor reads a full baseline and stores nothing, exactly as
    /// an untouched container reads its CNTO list.
    @Test func anUntouchedActorReadsAFullBaselineWithoutStoringOne() {
        let (runtime, store) = self.runtime()
        let holder = holder()
        #expect(runtime.current(of: holder) == ActorValues(health: 100, magicka: 80, stamina: 60))
        #expect(!runtime.hasRuntimeState(holder))
        #expect(store.dirtyCount == 0)
    }

    /// The first mutation materializes the baseline, so a 20-point hit on a
    /// 100-health actor stores 80 rather than a -20 delta.
    @Test func theFirstMutationMaterializesTheBaseline() {
        let (runtime, store) = self.runtime()
        let holder = holder()
        let state = runtime.damage(.health, by: 20, on: holder)
        #expect(state.current.health == 80)
        #expect(state.current.magicka == 80)
        #expect(runtime.hasRuntimeState(holder))
        #expect(store.dirtyCount == 1)
    }

    // MARK: - Damage and restore

    @Test func aBlowTakesHealthBelowZeroAndSetsTheZeroHealthFlag() {
        let (runtime, _) = self.runtime()
        let holder = holder()
        runtime.damage(.health, by: 40, on: holder)
        #expect(!runtime.hasZeroHealth(holder))
        let state = runtime.damage(.health, by: 500, on: holder)
        #expect(state.current.health == -440)
        #expect(state.hasZeroHealth)
        #expect(runtime.hasZeroHealth(holder))
        #expect(runtime.fractions(of: holder).health == 0)
        #expect(runtime.damage(.magicka, by: 500, on: holder).current.magicka == 0)
    }

    @Test func restoreCapsAtTheDerivedMaximum() {
        let (runtime, _) = self.runtime()
        let holder = holder()
        runtime.damage(.stamina, by: 50, on: holder)
        let state = runtime.restore(.stamina, by: 1000, on: holder)
        #expect(state.current.stamina == 60)
    }

    /// A negative or non-finite amount changes nothing rather than healing: a
    /// negative weapon damage must not become a heal.
    @Test func nonPositiveAmountsChangeNothing() {
        let (runtime, store) = self.runtime()
        let holder = holder()
        for amount in [Float(0), -25, .nan, .infinity] {
            runtime.damage(.health, by: amount, on: holder)
            runtime.restore(.health, by: amount, on: holder)
        }
        #expect(store.dirtyCount == 0)
        #expect(runtime.current(of: holder).health == 100)
    }

    @Test func setClampsIntoRange() {
        let (runtime, _) = self.runtime()
        let holder = holder()
        #expect(runtime.set(.magicka, to: 500, on: holder).current.magicka == 80)
        #expect(runtime.set(.magicka, to: -5, on: holder).current.magicka == 0)
        #expect(runtime.set(.magicka, to: .nan, on: holder).current.magicka == 0)
    }

    @Test func restoreAllRefillsEverything() {
        let (runtime, _) = self.runtime()
        let holder = holder()
        runtime.damage(.health, by: 90, on: holder)
        runtime.damage(.magicka, by: 90, on: holder)
        let state = runtime.restoreAll(on: holder)
        #expect(state.current == ActorValues(health: 100, magicka: 80, stamina: 60))
    }

    /// Reset drops the component so the actor re-derives from records again,
    /// which is the component-level counterpart of a store reset.
    @Test func resetDropsTheRuntimeState() {
        let (runtime, store) = self.runtime()
        let holder = holder()
        runtime.damage(.health, by: 30, on: holder)
        #expect(runtime.reset(holder))
        #expect(!runtime.hasRuntimeState(holder))
        #expect(store.dirtyCount == 0)
        #expect(runtime.current(of: holder).health == 100)
        #expect(!runtime.reset(holder))
    }

    // MARK: - Fractions and the zero maximum

    @Test func fractionsAreCurrentOverMaximum() {
        let (runtime, _) = self.runtime()
        let holder = holder()
        runtime.damage(.health, by: 25, on: holder)
        let fractions = runtime.fractions(of: holder)
        #expect(fractions.health == 0.75)
        #expect(fractions.magicka == 1)
    }

    /// An actor with no maximum reads empty rather than full, which is the one
    /// reading a player must not be given.
    @Test func aZeroMaximumReadsEmpty() {
        let (runtime, _) = self.runtime(maximums: .zero)
        let holder = holder()
        #expect(runtime.current(of: holder) == .zero)
        #expect(runtime.fractions(of: holder) == .zero)
        #expect(runtime.hasZeroHealth(holder))
    }

    // MARK: - Regeneration

    /// "Health Regen: The percentage of total Health that is regenerated each
    /// second" (<https://ck.uesp.net/wiki/Race>), so one second of 5%/s on a
    /// 60-stamina actor restores 3. `fDamagedStaminaRegenDelay` pauses the first
    /// 0.5 s, so only 1.5 comes back.
    @Test func regenerationRestoresThePercentPerSecondAfterTheDamagePause() {
        let (runtime, _) = self.runtime(regen: ActorValues(health: 0, magicka: 0, stamina: 5))
        let holder = holder()
        runtime.damage(.stamina, by: 30, on: holder)
        for _ in 0 ..< 60 {
            runtime.stepRegeneration(over: [holder])
        }
        #expect(abs(runtime.current(of: holder).stamina - 31.5) < 0.001)
    }

    /// A bow zoom's pause outlasts the short pause after damage: no stamina returns until
    /// `fBowZoomStaminaRegenDelay` (3 s) has passed.
    @Test func aBowZoomPauseHoldsStaminaForItsSetting() {
        let (runtime, _) = self.runtime(regen: ActorValues(health: 0, magicka: 0, stamina: 5))
        let holder = holder()
        runtime.damage(.stamina, by: 30, on: holder)
        runtime.pauseRegeneration(
            .stamina, on: holder, for: RegenerationSettings.vanilla.bowZoomStaminaDelay
        )
        for _ in 0 ..< 170 {
            runtime.stepRegeneration(over: [holder])
        }
        #expect(runtime.current(of: holder).stamina == 30)
        #expect(runtime.regenerationPause(.stamina, of: holder) > 0)
        for _ in 0 ..< 20 {
            runtime.stepRegeneration(over: [holder])
        }
        #expect(runtime.current(of: holder).stamina > 30)
    }

    @Test func combatMultipliesEachRate() {
        var settings = RegenerationSettings.vanilla
        settings.staminaDelay = 0
        let (runtime, _) = self.runtime(
            regen: ActorValues(health: 0, magicka: 0, stamina: 5), regeneration: settings
        )
        let holder = holder()
        runtime.damage(.stamina, by: 30, on: holder)
        for _ in 0 ..< 60 {
            runtime.stepRegeneration(over: [holder]) { _ in
                RegenerationSituation(isInCombat: true, isCasting: false)
            }
        }
        #expect(abs(runtime.current(of: holder).stamina - 31.05) < 0.001)
    }

    @Test func anNPCCastingRegeneratesMagickaOnlyWhenTheSettingAllowsIt() {
        var settings = RegenerationSettings.vanilla
        settings.magickaDelay = 0
        let casting = RegenerationSituation(isInCombat: false, isCasting: true)
        let (still, _) = runtime(regen: ActorValues(repeating: 50), regeneration: settings)
        still.damage(.magicka, by: 40, on: holder())
        still.stepRegeneration(over: [holder()]) { _ in casting }
        #expect(still.current(of: holder()).magicka == 40)

        settings.npcMagickaDuringCast = true
        let (moving, _) = runtime(regen: ActorValues(repeating: 50), regeneration: settings)
        moving.damage(.magicka, by: 40, on: holder())
        moving.stepRegeneration(over: [holder()]) { _ in casting }
        #expect(moving.current(of: holder()).magicka > 40)
    }

    @Test func regenerationCapsAtTheMaximum() {
        let (runtime, _) = self.runtime(regen: ActorValues(repeating: 100))
        let holder = holder()
        runtime.damage(.magicka, by: 5, on: holder)
        for _ in 0 ..< 600 {
            runtime.stepRegeneration(over: [holder])
        }
        #expect(runtime.current(of: holder).magicka == 80)
    }

    /// Health does not regenerate at zero: whether a dead actor comes back is
    /// item 15.6's decision, not this layer's.
    @Test func healthDoesNotRegenerateAtZero() {
        let (runtime, _) = self.runtime(regen: ActorValues(repeating: 50))
        let holder = holder()
        runtime.damage(.health, by: 1000, on: holder)
        runtime.damage(.magicka, by: 40, on: holder)
        for _ in 0 ..< 60 {
            runtime.stepRegeneration(over: [holder])
        }
        #expect(runtime.current(of: holder).health < 0)
        #expect(runtime.current(of: holder).magicka > 40)
    }

    /// A zero regen rate writes nothing at all, so a full session of ticks
    /// leaves the store clean.
    @Test func aZeroRateWritesNothing() {
        let (runtime, store) = self.runtime()
        for _ in 0 ..< 100 {
            runtime.stepRegeneration(over: [holder()])
        }
        #expect(store.dirtyCount == 0)
    }

    // MARK: - Fixed step and the menu-pause rule

    /// The established menu-pause rule reaches this layer as delta 0: it
    /// advances nothing, regenerates nothing, and is safe every frame.
    @Test func aZeroDeltaAdvancesNothing() {
        let (runtime, store) = self.runtime(regen: ActorValues(repeating: 100))
        var accumulator = 0.0
        let holder = holder()
        runtime.damage(.stamina, by: 30, on: holder)
        let before = runtime.current(of: holder)
        for _ in 0 ..< 1000 {
            #expect(runtime.advance(delta: 0, accumulator: &accumulator, over: [holder]) == 0)
        }
        #expect(accumulator == 0)
        #expect(runtime.current(of: holder) == before)
        #expect(store.dirtyCount == 1)
    }

    /// A negative or non-finite delta is treated the same way rather than run
    /// backwards.
    @Test func aNegativeOrNonFiniteDeltaAdvancesNothing() {
        let (runtime, _) = self.runtime(regen: ActorValues(repeating: 100))
        var accumulator = 0.0
        for delta in [Float(-1), .nan, .infinity] {
            #expect(runtime.advance(delta: delta, accumulator: &accumulator, over: []) == 0)
        }
        #expect(accumulator == 0)
    }

    @Test func advanceRunsWholeStepsAndCarriesTheRemainder() {
        let (runtime, _) = self.runtime(regen: ActorValues(repeating: 100))
        var accumulator = 0.0
        let holder = holder()
        // A quarter of a fixed step, four times, is one whole step.
        let quarter = Float(ActorValueRuntime.fixedStepSeconds / 4)
        for _ in 0 ..< 3 {
            #expect(runtime.advance(
                delta: quarter, accumulator: &accumulator, over: [holder]
            ) == 0)
        }
        #expect(runtime.advance(delta: quarter, accumulator: &accumulator, over: [holder]) == 1)
    }

    /// A multi-second stall cannot spend minutes regenerating in one frame.
    @Test func advanceCapsTheStepsPerCall() {
        let (runtime, _) = self.runtime(regen: ActorValues(repeating: 100))
        var accumulator = 0.0
        let steps = runtime.advance(delta: 30, accumulator: &accumulator, over: [holder()])
        #expect(steps == ActorValueRuntime.maximumStepsPerAdvance)
        #expect(accumulator
            <= ActorValueRuntime.fixedStepSeconds
            * Double(ActorValueRuntime.maximumStepsPerAdvance))
    }

    /// Regeneration is deterministic across collection order: the runtime sorts
    /// by `ReferenceKey`, so the same set of actors ends in the same state.
    @Test func regenerationIsDeterministicAcrossHolderOrder() {
        let holders = (1 ... 4).map { index in
            ActorValueHolder(
                key: .plugin(name: "skyrim.esm", objectID: UInt32(index)),
                subject: .actor(base: FormID(UInt32(index)))
            )
        }
        var snapshots: [WorldStateSnapshot] = []
        for order in [holders, holders.reversed()] {
            let (runtime, store) = self.runtime(regen: ActorValues(repeating: 2))
            for holder in order {
                runtime.damage(.health, by: 40, on: holder)
            }
            for _ in 0 ..< 30 {
                runtime.stepRegeneration(over: Array(order))
            }
            snapshots.append(store.snapshot())
        }
        #expect(snapshots[0].entries == snapshots[1].entries)
    }
}

struct ActorValueComponentTests {
    /// The type's one invariant: every value is finite, and only health can be negative.
    @Test func initNormalizesNegativeAndNonFiniteValues() {
        let state = ActorValueState(current: ActorValues(health: -5, magicka: .nan, stamina: -3))
        #expect(state.current == ActorValues(health: -5, magicka: 0, stamina: 0))
        #expect(state.hasZeroHealth)
    }

    @Test func clampedPullsEveryValueInsideItsMaximum() {
        let state = ActorValueState(current: ActorValues(repeating: 500))
            .clamped(to: ActorValues(health: 100, magicka: 0, stamina: 250))
        #expect(state.current == ActorValues(health: 100, magicka: 0, stamina: 250))
    }

    @Test func erasureRoundTripsThroughTheComponentValue() {
        let state = ActorValueState(current: ActorValues(health: 7, magicka: 8, stamina: 9))
        #expect(ActorValueState(erased: state.erased) == state)
        #expect(ActorValueState.componentKind == .actorValues)
        #expect(state.erased.kind == .actorValues)
        #expect(ActorValueState(erased: ReferenceEnableState.enabled.erased) == nil)
    }
}
