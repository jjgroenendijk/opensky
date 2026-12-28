// Active-effect accounting: applies a magic item's effects, stores the timed ones, and
// ticks them on the regeneration step, writing through `WorldStateStore.set`. Nothing
// throws: an unresolved EFID, an unimplemented archetype or a false condition is a tally
// entry, and the other effects still apply. See docs/skyrim/magic/active-effects.md.

import Foundation
public import OpenSkyActorsInterface
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyWorldState

@MainActor
public struct ActiveEffectRuntime {
    /// Simulation step effects advance in, matching `ActorValueRuntime` so a
    /// frame drives both the same way. 1/60 s.
    public static let fixedStepSeconds = ActorValueStep.fixedStepSeconds

    /// Most whole steps one `advance(delta:)` runs, so a multi-second stall
    /// cannot spend minutes ticking effects in a single frame.
    public static let maximumStepsPerAdvance = ActorValueStep.maximumStepsPerAdvance

    /// The actor-value surface every application ultimately writes through.
    public let values: any ActorValueAccess
    /// Load-order MGEF lookup behind every EFID.
    public let effects: MagicEffectStore
    /// What an effect entry's CTDA list is evaluated against.
    ///
    /// A whole context rather than a yes/no closure, so the same evaluator the
    /// rest of the engine uses answers here and an unevaluatable condition is
    /// the documented reason-tagged false rather than a silent pass.
    public var conditions: ConditionContext
    /// What the runtime did and declined to do. Not `private(set)`: the tick
    /// half lives in `ActiveEffectRuntimeTick.swift` and a file-private setter
    /// would put it out of reach there.
    public var tally = ActiveEffectTally()
    /// What the last `apply` did with its entries, for the caster's notices.
    public private(set) var lastApplication = ApplicationTally()
    /// The tick walks holders in key order; this keeps that order between frames.
    /// Internal, because the tick half reads it from another file.
    var holderOrder = ReferenceKeyOrder()
    /// World changes the effects asked for, oldest first. The coordinator drains
    /// them after each change.
    public var worldActions: [MagicWorldAction] = []
    /// Actors a hostile effect just started on, which react with pain
    /// (docs/skyrim/formats/magic-records.md#mgef-data).
    var pained: [ReferenceKey] = []
    /// Health healing effects gave back since the coordinator last drained it.
    var healing: [MagicHealingUse] = []
    /// Actors a Harmony-shaped calm reached, which forget a pickpocket catch.
    var calmedAround: [ReferenceKey] = []
    /// The actor-value holder of a caster, for Absorb. Only the player without a world.
    var holderResolver: (ReferenceKey) -> ActorValueHolder? = { key in
        key == .player ? .player : nil
    }

    /// The difficulty's factor on the health an effect takes from an actor.
    var healthLossFactor: (ActorValueHolder) -> Float = { _ in 1 }

    /// What kind of record a source is, for the cures.
    var sourceCategory: (ActiveEffectSource) -> ActiveEffectSourceCategory = { _ in .other }
    /// Whether an actor carries `ActorTypeUndead`, for Turn Undead.
    var isUndead: (ActorValueHolder) -> Bool = { _ in false }
    /// Why a world archetype cannot act on an actor, such as Enhance Weapon on empty
    /// hands. Nil lets it act.
    var worldRefusal: (MagicWorldArchetype, ActorValueHolder)
        -> MagicEffectPlanFailure? = { _, _ in nil }

    /// The game settings that scale a Value and Parts magnitude.
    public var valueAndParts = MagicValueAndPartsScale()
    /// The game settings for wards and the world, such as how fast a ward builds up.
    public var world = MagicWorldSettings.vanilla
    /// The spell-side `CTDA` list of the entry a stored effect came from, which is
    /// checked again every second. Nil when the source is not known here.
    var entryConditions: (ActiveEffect) -> ConditionList? = { _ in nil }
    /// Seconds toward the next condition check. Internal for the tick file.
    var conditionClock: Float = 0
    /// What the effects being applied right now came from, for `EffectWasDualCast`
    /// and the absorb step. The caller sets it around one `apply`.
    public var application = MagicApplicationContext()

    public init(
        values: any ActorValueAccess,
        effects: MagicEffectStore,
        conditions: ConditionContext = ConditionContext()
    ) {
        self.values = values
        self.effects = effects
        self.conditions = conditions
    }

    public var store: WorldStateStore {
        values.store
    }

    // MARK: - Reading

    /// Every effect currently acting on `holder`.
    public func state(of holder: ActorValueHolder) -> ActiveEffectState {
        store.component(ActiveEffectState.self, for: holder.key) ?? ActiveEffectState()
    }

    /// `holder`'s effects in application order.
    public func active(on holder: ActorValueHolder) -> [ActiveEffect] {
        state(of: holder).effects
    }

    /// Whether `holder` carries an application of `effect`, as `HasMagicEffect` needs.
    func hasMagicEffect(_ effect: ReferenceKey, on holder: ActorValueHolder) -> Bool {
        state(of: holder).hasEffect(effect)
    }

    // MARK: - Applying

    /// Applies one magic item's effects to `target`, each on its own: instant ones move
    /// the value now, timed ones are stored. `isConstant` (a worn enchantment) makes each a
    /// `constant` effect. Returns the stored timed effects, in order.
    @discardableResult
    public mutating func apply(
        _ entries: [MagicItemEffect],
        fromPlugin pluginName: String,
        source: ActiveEffectSource,
        caster: ReferenceKey? = nil,
        isConstant: Bool = false,
        on target: ActorValueHolder
    ) -> [ActiveEffect] {
        Storing.apply(
            &self,
            entries,
            from: (plugin: pluginName, source: source),
            caster: caster,
            isConstant: isConstant,
            on: target
        )
    }

    // MARK: - Dispelling

    /// Removes every effect on `holder` that `predicate` selects, handing back
    /// whatever modifier slot each of them owned.
    ///
    /// - Returns: how many effects were removed.
    @discardableResult
    public mutating func dispel(
        on holder: ActorValueHolder,
        where predicate: (ActiveEffect) -> Bool
    ) -> Int {
        let state = state(of: holder)
        let doomed = state.effects.filter(predicate)
        guard !doomed.isEmpty else { return 0 }
        release(doomed, on: holder)
        write(state.removing(sequences: Set(doomed.map(\.sequence))), for: holder)
        settlePeaks(on: holder)
        tally.noteDispelled(doomed.count)
        return doomed.count
    }

    /// Removes every effect on `holder` — the Dispel archetype's shape, and
    /// what a dev control offers.
    @discardableResult
    mutating func dispelAll(on holder: ActorValueHolder) -> Int {
        dispel(on: holder) { _ in true }
    }

    // MARK: - Reload

    /// Rebuilds each stored effect's temporary modifier after a load, because the save
    /// skips that slot (`ChunkTag.actorValueOverrides`). Returns the values rebuilt.
    @discardableResult
    public func reestablishModifiers(on holder: ActorValueHolder) -> Int {
        let owned = state(of: holder).ownedModifiers
        for (index, amount) in owned.sorted(by: { $0.key < $1.key }) {
            values.setModifier(amount, for: .temporary, at: index, on: holder)
        }
        return owned.count
    }

    // MARK: - Private

    /// Whether an effect entry's conditions hold for `target`.
    ///
    /// An empty list is true, which is what an unconditioned entry means; a
    /// list this engine cannot evaluate is false and is counted, never a silent
    /// pass. Both run-ons name the target: an effect entry's conditions are
    /// asked about the actor receiving the effect.
    mutating func allows(
        _ list: ConditionList,
        on target: ActorValueHolder
    ) -> Bool {
        guard !list.conditions.isEmpty else { return true }
        var context = conditions
        context.subject = target.key
        context.target = target.key
        context[resolution: MagicApplicationContext.self] = application
        let holds = EntryConditions.holds(list, in: &context)
        conditions.random = context.random
        return holds
    }

    /// Stores a timed effect, applying the stacking rules first.
    ///
    /// - Returns: the stored effect, or nil when a stacking rule refused it.
    private mutating func storeTimed(
        _ application: MagicEffectApplication,
        source: ActiveEffectSource,
        caster: ReferenceKey?,
        on target: ActorValueHolder,
        suspended: Bool = false
    ) -> ActiveEffect? {
        if application.refusesRecast, state(of: target).hasEffect(application.effect) {
            tally.noteRecastRefused()
            return nil
        }
        if let restarted = recastEnchantment(application, source: source, on: target) {
            return restarted
        }
        clearRivals(of: application, from: source, on: target)
        var state = state(of: target)
        let sequence = state.nextSequence
        if application.stackKeyword != nil {
            replaceEarlierCast(of: application, from: (source, caster), on: target)
            state = self.state(of: target)
        }
        var effect = ActiveEffect(
            sequence: sequence,
            source: source,
            effect: application.effect,
            caster: caster,
            mode: application.mode,
            isDetrimental: application.isDetrimental,
            duration: application.duration,
            taper: application.taper,
            values: application.values,
            stackKeyword: application.stackKeyword
        )
        effect.wasDualCast = self.application.isDualCast
        if suspended {
            effect = effect.suspended(true)
        } else if appliesAtOnce(application) {
            applyAccumulateAtOnce(effect, on: target)
        } else if holdsSlot(effect), !grows(application) {
            effect = effect.owningModifiers(claim(effect, on: target))
        }
        write(state.adding(effect), for: target)
        if !suspended, let action = worldAction(.began, of: effect, on: target) {
            worldActions.append(action)
        }
        tally.noteApplied()
        guard application.stackKeyword != nil else { return effect }
        settlePeaks(on: target)
        return self.state(of: target).effects.first { $0.sequence == sequence }
    }

    /// Adds each of `effect`'s values to the temporary modifier slot, reporting
    /// what it now owns.
    func claim(_ effect: ActiveEffect, on target: ActorValueHolder) -> [Int32: Float] {
        var owned: [Int32: Float] = [:]
        for value in effect.values where ActorValueIdentity.isVanilla(index: value.index) {
            let delta = aggressionShare(of: effect, at: value.index, on: target)
                ?? effect.delta(of: value)
            guard values.addModifier(delta, to: .temporary, at: value.index, on: target) else {
                continue
            }
            owned[value.index] = delta
        }
        return owned
    }

    /// Returns every slot `doomed` holds, so the value goes back where it was. A
    /// primary's current value drops with its maximum but stays at least 1
    /// (<https://en.uesp.net/wiki/Skyrim:Fortify_Health>), so expiry never kills.
    public mutating func release(_ doomed: [ActiveEffect], on holder: ActorValueHolder) {
        Storing.release(&self, doomed, on: holder)
    }

    /// What a primary is left with when an expiring modifier would otherwise
    /// empty it: "at least 1 health point" (UESP, Fortify Health).
    public static let expiryFloor: Float = 1

    /// Stores `state`, dropping the whole component once it is empty so an
    /// actor whose effects all expired stops being dirty for this slot.
    /// Internal for the reason `release` is.
    public func write(_ state: ActiveEffectState, for holder: ActorValueHolder) {
        store.writeActiveEffects(state, for: holder)
    }
}

extension ActiveEffectRuntime {
    /// Stores a zero-duration effect and removes it again, so its scripts see
    /// `OnEffectStart` and then `OnEffectFinish`, as in the game.
    private func pulse(
        _ application: MagicEffectApplication,
        source: ActiveEffectSource,
        caster: ReferenceKey?,
        on target: ActorValueHolder
    ) {
        let state = state(of: target)
        let effect = ActiveEffect(
            sequence: state.nextSequence, source: source, effect: application.effect,
            caster: caster, mode: application.mode, isDetrimental: application.isDetrimental,
            duration: 0, values: []
        )
        write(state.adding(effect), for: target)
        write(state, for: target)
    }
}

extension WorldStateStore {
    /// Drops the whole component once it is empty, so an actor whose effects all
    /// expired stops being dirty for this slot.
    func writeActiveEffects(_ state: ActiveEffectState, for holder: ActorValueHolder) {
        if state.isEmpty {
            reset(.activeEffects, for: holder.key)
        } else {
            set(state, for: holder.key, in: holder.cell)
        }
    }
}

nonisolated extension MagicEffectStore {
    /// What one effect entry does, with its keywords resolved from the effect's plugin.
    func plan(
        _ resolved: ResolvedMagicEffect, entry: MagicItemEffect, isConstant: Bool,
        valueAndParts: MagicValueAndPartsScale
    ) -> MagicEffectPlanner.Outcome {
        MagicEffectPlanner.plan(
            effect: resolved,
            entry: entry,
            isConstant: isConstant,
            valueAndParts: valueAndParts,
            resolveKeyword: { link in
                self.resolvedID(link, fromPlugin: resolved.sourcePlugin)
                    .map(ReferenceKey.init(resolved:))
            }
        )
    }
}

nonisolated extension ResolvedMagicEffect {
    var hasScripts: Bool {
        !effect.scriptData.scripts.isEmpty
    }
}

nonisolated extension ActiveEffectRuntime {
    /// The condition evaluator step of `allows`.
    enum EntryConditions {
        /// Evaluates `list` in `context`, keeping the random draws it made.
        static func holds(_ list: ConditionList, in context: inout ConditionContext) -> Bool {
            var evaluator = ConditionEvaluator(context: context)
            let outcome = evaluator.evaluate(list)
            context.random = evaluator.context.random
            return outcome.isTrue
        }
    }
}

extension ActiveEffectRuntime {
    /// Stores and releases timed effects on an actor.
    enum Storing {}
}

extension ActiveEffectRuntime.Storing {
    /// Whether the start of `effect` hurts its target: it is hostile, is not painless, and
    /// comes from no ability.
    private static func hurts(
        _ effect: ResolvedMagicEffect, from source: ActiveEffectSource
    ) -> Bool {
        guard let flags = effect.effect.data?.flags else { return false }
        let isAbility = switch source.kind {
        case .ability, .equipAbility, .perk: true
        case .potion, .ingredient, .spell, .enchantment: false
        }
        return flags.contains(.hostile) && !flags.contains(.painless) && !isAbility
    }

    static func apply(
        _ owner: inout ActiveEffectRuntime,
        _ entries: [MagicItemEffect],
        from origin: (plugin: String, source: ActiveEffectSource),
        caster: ReferenceKey? = nil,
        isConstant: Bool = false,
        on target: ActorValueHolder
    ) -> [ActiveEffect] {
        let (pluginName, source) = origin
        var stored: [ActiveEffect] = []
        owner.lastApplication = .beginning(at: owner.state(of: target).nextSequence)
        for entry in entries {
            guard let resolved = owner.effects.resolve(entry, fromPlugin: pluginName) else {
                owner.tally.noteUnresolvedEffect()
                owner.lastApplication.skip("unresolved")
                continue
            }
            // "Effect-side conditions are checked when an effect is applied and
            // determine whether an actor will ever receive the effect, while
            // spell-side conditions determine when the effect is active."
            // (<https://ck.uesp.net/wiki/Magic_Effect>)
            guard owner.allows(resolved.effect.conditions, on: target) else {
                owner.tally.noteEffectConditionSkipped()
                owner.lastApplication.skip("effectConditions")
                continue
            }
            let entryHolds = owner.allows(entry.conditions, on: target)
            guard entryHolds || isConstant else {
                owner.tally.noteConditionSkipped()
                owner.lastApplication.skip("entryConditions")
                continue
            }
            let outcome = owner.effects.plan(
                resolved, entry: entry, isConstant: isConstant, valueAndParts: owner.valueAndParts
            )
            switch outcome {
            case let .skip(reason):
                owner.tally.note(reason)
                owner.lastApplication.noteUnimplemented(reason)
            case let .apply(application):
                if let reason = owner.refusal(of: application, on: target) {
                    owner.tally.note(reason)
                    owner.lastApplication.note(reason)
                    continue
                }
                owner.lastApplication.landed += 1
                owner.lastApplication.outcomes.append(application.isInstant ? "landed" : "stored")
                if entryHolds {
                    if hurts(resolved, from: source) {
                        owner.pained.append(target.key)
                    }
                    owner.actOnce(application, caster: caster, on: target)
                }
                if application.isInstant {
                    owner.tally.noteInstant()
                    if resolved.hasScripts {
                        owner.pulse(application, source: source, caster: caster, on: target)
                    }
                } else if
                    let effect = owner.storeTimed(
                        application,
                        source: source,
                        caster: caster,
                        on: target,
                        suspended: !entryHolds
                    )
                {
                    stored.append(effect)
                }
            }
        }
        return stored
    }

    static func release(
        _ owner: inout ActiveEffectRuntime,
        _ doomed: [ActiveEffect],
        on holder: ActorValueHolder
    ) {
        let endsLastWard = owner.endsLastWard(doomed, on: holder)
        defer {
            if endsLastWard {
                owner.clearWardPowerDamage(on: holder)
            }
        }
        for effect in doomed {
            if let action = owner.worldAction(.ended, of: effect, on: holder) {
                owner.worldActions.append(action)
            }
            for value in effect.values where value.applied != 0 {
                let kind = ActorValueIdentity.kind(at: value.index)
                let before = kind.map { owner.values.current(of: holder)[$0] }
                owner.values.addModifier(
                    -value.applied,
                    to: .temporary,
                    at: value.index,
                    on: holder
                )
                if
                    let kind, let before, before > 0,
                    owner.values.current(of: holder)[kind] < ActiveEffectRuntime.expiryFloor
                {
                    owner.values.set(kind, to: ActiveEffectRuntime.expiryFloor, on: holder)
                }
            }
        }
    }
}
