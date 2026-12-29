// The archetype half of the active-effect runtime: target checks, the effects
// that act once (dispels, cures, absorb, world actions), the growing value of
// Accumulate Magnitude, and the influence the combat loop reads.
// See docs/skyrim/magic/archetypes.md.

import Foundation
import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface

/// What kind of record put an effect on an actor, as the cures ask it.
nonisolated enum ActiveEffectSourceCategory: Equatable, Sendable {
    /// A `SPEL` of type Disease.
    case disease
    /// A `SPEL` of type Addiction.
    case addiction
    /// An `ALCH` with the Poison flag.
    case poison
    case other
}

/// One thing the session must do for an effect that changes the world.
nonisolated public struct MagicWorldAction: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case began
        case ended
    }

    let phase: Phase
    let archetype: MagicWorldArchetype
    /// The MGEF, whose associated item names the hazard, weapon, or spell.
    let effect: ReferenceKey
    let target: ActorValueHolder
    let magnitude: Float
    /// Who cast the effect, where one is known.
    var caster: ReferenceKey?
    /// The spell of an effect that acts once.
    var source: ReferenceKey?
    /// The stored effect's sequence on `target`. An effect that acts once has the number it
    /// gets when it is stored.
    var sequence: UInt64 = 0
    /// The EFIT duration, seconds, of an effect that acts once.
    var duration: Float = 0
    /// The EFIT area, feet, of an effect that acts once or begins.
    var area: UInt32 = 0
    var isDual = false
}

extension ActiveEffectRuntime {
    /// The rule of the MGEF a stored effect applies.
    public func rule(of effect: ActiveEffect) -> MagicArchetypeRule? {
        effects.effect(key: effect.effect)?.effect.data
            .flatMap { MagicArchetypeRule.rule(for: $0.archetype) }
    }

    // MARK: - Influence

    /// The behaviour `holder`'s running effects force on it.
    public func influence(on holder: ActorValueHolder) -> ActorMagicInfluence {
        var influence = ActorMagicInfluence.none
        // In start order: each of Calm and Frenzy sets the Aggression it wants, so the later
        // one wins while both run.
        for effect in active(on: holder) {
            guard case let .influence(kind) = rule(of: effect) else { continue }
            switch kind {
            case .calm: (influence.isCalmed, influence.isFrenzied) = (true, false)
            case .frenzy: (influence.isCalmed, influence.isFrenzied) = (false, true)
            case .demoralize, .turnUndead: influence.isFrightened = true
            case .rally: influence.isRallied = true
            case .paralysis: influence.isParalysed = true
            case .etherealize: influence.isEthereal = true
            }
        }
        return influence
    }

    /// Ends Invisibility and Etherealize, because `holder` acted. Returns how many effects
    /// ended. The actions: docs/skyrim/magic/archetypes.md.
    @discardableResult
    public mutating func breakConcealment(on holder: ActorValueHolder) -> Int {
        let concealing: [MagicArchetypeRule] = [
            .heldFlag(actorValue: MagicArchetypeRule.invisibilityActorValue),
            .influence(.etherealize)
        ]
        return end(concealing, on: holder)
    }

    /// Ends Calm on an attacked actor (docs/skyrim/magic/archetypes.md#influence).
    @discardableResult
    public mutating func endCalm(on holder: ActorValueHolder) -> Int {
        end([.influence(.calm)], on: holder)
    }

    private mutating func end(
        _ rules: [MagicArchetypeRule], on holder: ActorValueHolder
    ) -> Int {
        let ending = active(on: holder).filter { effect in
            rule(of: effect).map { rules.contains($0) } ?? false
        }
        guard !ending.isEmpty else { return 0 }
        let sequences = Set(ending.map(\.sequence))
        return dispel(on: holder) { sequences.contains($0.sequence) }
    }

    /// Whether the MGEF's own conditions hold with `holder` as the subject and `target` as
    /// the target. Grab Actor asks this of the actor it found.
    mutating func effectConditionsHold(
        _ effect: ReferenceKey, on holder: ActorValueHolder, facing target: ReferenceKey
    ) -> Bool {
        guard let resolved = effects.effect(key: effect) else { return false }
        return allows(resolved.effect.conditions, on: holder, facing: target)
    }

    // MARK: - Target checks

    /// Why `application` cannot act on `target`, or nil when it can.
    func refusal(
        of application: MagicEffectApplication,
        on target: ActorValueHolder
    ) -> MagicEffectPlanFailure? {
        guard let rule = application.rule else { return nil }
        if rule == .influence(.turnUndead), !isUndead(target) {
            return .notUndead
        }
        if case let .world(archetype) = rule, let reason = worldRefusal(archetype, target) {
            return reason
        }
        if rule.capsTargetLevel {
            let level = Float(values.level(of: target))
            if level > application.magnitude {
                return .aboveLevelCap(application.archetype)
            }
        }
        return nil
    }

    // MARK: - Acting once

    /// Carries out everything an application does at the moment it lands.
    mutating func actOnce(
        _ application: MagicEffectApplication,
        caster: ReferenceKey?,
        on target: ActorValueHolder
    ) {
        switch application.rule {
        case nil, .actorValues, .valueAndParts:
            guard application.hitsAtOnce else { return }
            moveValues(application, caster: caster, on: target)
        case .absorb:
            guard application.hitsAtOnce else { return }
            for value in application.values {
                absorb(
                    value.magnitude,
                    at: value.index,
                    application.isDetrimental,
                    (caster, target)
                )
            }
        case let .dispel(filter):
            dispelMatching(filter, on: target)
        case let .world(archetype) where application.rule?.actsOnce == true:
            guard archetype != .stagger || !isStaggerImmune(target) else { return }
            var action = MagicWorldAction(
                phase: .began,
                archetype: archetype,
                effect: application.effect,
                target: target,
                magnitude: application.magnitude
            )
            action.caster = caster
            action.source = actingSource?.record
            action.duration = application.duration
            action.area = application.area
            if archetype == .spawnHazard {
                (action.area, action.duration) = appliedReach
            }
            action.sequence = state(of: target).nextSequence
            worldActions.append(action)
        case .influence(.calm) where application.spreadsFromCaster && target.key != caster:
            calmedAround.append(target.key)
        case .world, .carrier, .influence, .heldFlag, .accumulate:
            break
        }
    }

    /// Stagger's duration "determines how long before the target can be staggered
    /// again", so a running stagger effect blocks a new one.
    private func isStaggerImmune(_ target: ActorValueHolder) -> Bool {
        active(on: target).contains { rule(of: $0) == .world(.stagger) }
    }

    private static let healthActorValue = ActorValueIdentity.index(named: "Health")

    /// Damages a value; the difficulty changes only what is taken from Health
    /// (docs/skyrim/magic/spell-delivery.md#who-may-be-harmed).
    func take(_ amount: Float, at index: Int32, from holder: ActorValueHolder) {
        let factor = index == Self.healthActorValue ? healthLossFactor(holder) : 1
        values.damage(at: index, by: amount * factor, on: holder)
    }

    /// Moves `application`'s values once: a detrimental effect damages them.
    private mutating func moveValues(
        _ application: MagicEffectApplication,
        caster: ReferenceKey?,
        on target: ActorValueHolder
    ) {
        for value in application.values where ActorValueIdentity.isVanilla(index: value.index) {
            if application.isDetrimental {
                take(value.magnitude, at: value.index, from: target)
            } else {
                restore(
                    value.magnitude, at: value.index, on: target,
                    from: HealingOrigin(
                        effect: application.effect, source: actingSource, caster: caster
                    )
                )
            }
        }
    }

    /// Takes up to `amount` of `index` from one side and gives what was taken to
    /// the other. "If not 'detrimental', will instead drain the caster to replenish
    /// the target."
    mutating func absorb(
        _ amount: Float,
        at index: Int32,
        _ isDetrimental: Bool,
        _ sides: (caster: ReferenceKey?, target: ActorValueHolder)
    ) {
        let (caster, target) = sides
        guard ActorValueIdentity.isVanilla(index: index), amount > 0 else { return }
        let casterHolder = caster.flatMap(holderResolver)
        let source = isDetrimental ? target : casterHolder
        let receiver = isDetrimental ? casterHolder : target
        guard let source else { return }
        let before = values.value(at: index, on: source) ?? 0
        take(amount, at: index, from: source)
        let taken = max(0, before - (values.value(at: index, on: source) ?? before))
        guard let receiver, taken > 0 else { return }
        values.restore(at: index, by: taken, on: receiver)
    }

    /// One step of an absorb that lasts: the receiver gains the whole amount, also when the
    /// other side had less left.
    func absorbOverTime(
        _ amount: Float,
        at index: Int32,
        _ isDetrimental: Bool,
        _ sides: (caster: ReferenceKey?, target: ActorValueHolder)
    ) {
        let casterHolder = sides.caster.flatMap(holderResolver)
        let source = isDetrimental ? sides.target : casterHolder
        let receiver = isDetrimental ? casterHolder : sides.target
        guard let source else { return }
        take(amount, at: index, from: source)
        guard let receiver else { return }
        values.restore(at: index, by: amount, on: receiver)
    }

    /// Removes the effects `filter` names from `target`.
    private mutating func dispelMatching(_ filter: MagicDispelFilter, on target: ActorValueHolder) {
        let doomed = active(on: target).filter { effect in
            switch filter {
            case .timed: !effect.isConstant
            case .disease: sourceCategory(effect.source) == .disease
            case .addiction: sourceCategory(effect.source) == .addiction
            case .poison: sourceCategory(effect.source) == .poison
            case .paralysis: rule(of: effect) == .influence(.paralysis)
            }
        }
        guard !doomed.isEmpty else { return }
        let sequences = Set(doomed.map(\.sequence))
        dispel(on: target) { sequences.contains($0.sequence) }
    }

    // MARK: - Stored effects

    /// Makes room for `application` before it is stored. "You may only have one
    /// cloak spell active at any given time, casting a second will cancel the
    /// first" (<https://en.uesp.net/wiki/Skyrim:Cloak>).
    mutating func clearRivals(
        of application: MagicEffectApplication, from source: ActiveEffectSource,
        on target: ActorValueHolder
    ) {
        dispelSharingKeywords(with: application, from: source, on: target)
        dispelSingleInstances(for: application, on: target)
        guard application.rule == .world(.cloak) else { return }
        let rivals = active(on: target).filter { rule(of: $0) == .world(.cloak) }
        guard !rivals.isEmpty else { return }
        let sequences = Set(rivals.map(\.sequence))
        dispel(on: target) { sequences.contains($0.sequence) }
    }

    /// `MGEF` flag Dispel with Keywords: the new effect ends the target's running effects
    /// that carry one of its keywords. Effects of the same spell stay.
    private mutating func dispelSharingKeywords(
        with application: MagicEffectApplication, from source: ActiveEffectSource,
        on target: ActorValueHolder
    ) {
        guard
            let own = effects.effect(key: application.effect),
            own.effect.data?.flags.contains(.dispelWithKeywords) == true
        else { return }
        let keywords = effects.keywordKeys(of: own)
        guard !keywords.isEmpty else { return }
        let doomed = active(on: target).filter { effect in
            guard effect.source != source, let other = effects.effect(key: effect.effect)
            else { return false }
            return !effects.keywordKeys(of: other).isDisjoint(with: keywords)
        }
        guard !doomed.isEmpty else { return }
        let sequences = Set(doomed.map(\.sequence))
        dispel(on: target) { sequences.contains($0.sequence) }
    }

    /// `MGEF` flag bit 18: the new effect ends the target's running effects that set it too.
    private mutating func dispelSingleInstances(
        for application: MagicEffectApplication, on target: ActorValueHolder
    ) {
        func isSingle(_ key: ReferenceKey) -> Bool {
            effects.effect(key: key)?.effect.data?.flags.contains(.singleInstance) == true
        }
        guard isSingle(application.effect) else { return }
        let sequences = Set(active(on: target).filter { isSingle($0.effect) }.map(\.sequence))
        guard !sequences.isEmpty else { return }
        dispel(on: target) { sequences.contains($0.sequence) }
    }

    /// Ends what a death ends: every running effect, abilities too, except Reanimate and
    /// one whose `MGEF` carries No Death Dispel.
    @discardableResult
    public mutating func dispelOnDeath(of target: ActorValueHolder) -> Int {
        let sequences = Set(active(on: target).filter { effect in
            guard rule(of: effect) != .world(.reanimate) else { return false }
            let flags = effects.effect(key: effect.effect)?.effect.data?.flags ?? []
            return !flags.contains(.noDeathDispel)
        }.map(\.sequence))
        return dispel(on: target) { sequences.contains($0.sequence) }
    }

    /// The world action a stored effect starts or ends, or nil for one that
    /// changes nothing outside its actor.
    func worldAction(
        _ phase: MagicWorldAction.Phase,
        of effect: ActiveEffect,
        on holder: ActorValueHolder
    ) -> MagicWorldAction? {
        guard let rule = rule(of: effect), case let .world(archetype) = rule else { return nil }
        if rule.actsOnce {
            // A hazard outlives an effect that ran its whole time.
            guard phase == .ended, archetype == .spawnHazard, !effect.isExpired else { return nil }
        }
        var action = MagicWorldAction(
            phase: phase,
            archetype: archetype,
            effect: effect.effect,
            target: holder,
            magnitude: effect.peakMagnitude
        )
        action.caster = effect.caster
        action.sequence = effect.sequence
        action.isDual = effect.wasDualCast
        action.area = effect.held?.entry.area ?? 0
        return action
    }

    /// Steps each Accumulate Magnitude effect's held value by its rate over `seconds`. The
    /// step is checked against the actor's current value, not the effect's own total, so a
    /// value above the cap comes down to it. Only an effect with `MGEF` bit 30 builds up.
    func accumulate(
        _ effect: ActiveEffect, on holder: ActorValueHolder, seconds: Float
    ) -> ActiveEffect {
        guard
            rule(of: effect) == .accumulate, !effect.isConstant,
            buildsOverTime(effect.effect), seconds > 0
        else { return effect }
        var owned: [Int32: Float] = [:]
        for value in effect.values where ActorValueIdentity.isVanilla(index: value.index) {
            let rate = accumulateRate(of: value, in: effect, on: holder)
            var change = rate * seconds
            if effect.isDetrimental {
                change = -change
            } else if let current = values.value(at: value.index, on: holder) {
                change = min(change, accumulateCap(of: value, on: holder) - current)
            }
            let wanted = value.applied + change
            guard change != 0, values.addModifier(
                change,
                to: .temporary,
                at: value.index,
                on: holder
            )
            else { continue }
            owned[value.index] = wanted
        }
        return owned.isEmpty ? effect : effect.owningModifiers(owned)
    }

    /// Whether the MGEF has bit 30, so its Accumulate Magnitude value builds up over time.
    func buildsOverTime(_ effect: ReferenceKey) -> Bool {
        effects.effect(key: effect)?.effect.data?.flags.contains(.accumulatesOverTime) ?? false
    }

    /// Per second: the ward rate for Ward Power, a flat 1.0 for any other actor value.
    func accumulateRate(
        of value: ActiveEffectValue, in effect: ActiveEffect, on holder: ActorValueHolder
    ) -> Float {
        guard value.index == WardPower.actorValue else { return 1 }
        let casterHolder = effect.caster.flatMap(holderResolver) ?? holder
        let skillIndex = effects.effect(key: effect.effect)?.effect.data?.magicSkill
        let skill = skillIndex
            .flatMap { ActorValueIdentity.isSkill(index: $0) ? $0 : nil }
            .flatMap { values.value(at: $0, on: casterHolder) } ?? 0
        return world.wardBuildRate(magnitude: value.magnitude, skill: skill)
    }

    /// The magnitude; for Ward Power the actor's ward cap wins when above 0.
    func accumulateCap(of value: ActiveEffectValue, on holder: ActorValueHolder) -> Float {
        guard value.index == WardPower.actorValue else {
            return value.magnitude
        }
        let cap = wardCap(of: holder)
        return cap > 0 ? cap : value.magnitude
    }

    /// The largest magnitude among `holder`'s active wards, or 0 with none.
    public func wardCap(of holder: ActorValueHolder, excluding: Set<UInt64> = []) -> Float {
        active(on: holder)
            .filter { !excluding.contains($0.sequence) && isWard($0) }
            .flatMap(\.values)
            .filter { $0.index == WardPower.actorValue }
            .map(\.magnitude)
            .max() ?? 0
    }

    /// An Accumulate Magnitude effect on Ward Power.
    func isWard(_ effect: ActiveEffect) -> Bool {
        rule(of: effect) == .accumulate
            && effect.values.contains { $0.index == WardPower.actorValue }
    }

    /// An Accumulate Magnitude effect without bit 30 applies its rate figure once, at the
    /// start, owning nothing: the end takes away 0 and the bonus stays.
    func applyAccumulateAtOnce(_ effect: ActiveEffect, on target: ActorValueHolder) {
        for value in effect.values where ActorValueIdentity.isVanilla(index: value.index) {
            let rate = accumulateRate(of: value, in: effect, on: target)
            values.addModifier(
                effect.isDetrimental ? -rate : rate, to: .temporary, at: value.index, on: target
            )
        }
    }
}

extension ActorValueAccess {
    func level(of holder: ActorValueHolder) -> Int {
        baseline(of: holder).level
    }
}
