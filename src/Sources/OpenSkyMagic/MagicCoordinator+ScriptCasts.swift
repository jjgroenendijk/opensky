// The casts that scripts order: each delivery, the area around it, and the concentration
// spells that keep running. See docs/skyrim/scripting/papyrus-spell-natives.md.

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

/// One scripted cast with its resolved spell.
struct ScriptedCastRun {
    let cast: ScriptedSpellCast
    let spell: ResolvedSpell
    let payload: SpellPayload
    /// The source when it is an actor.
    let actor: ActorValueHolder?
    var held: Float = 0
    /// The held time at which the spell is applied again. An actor's cast starts with one in
    /// its next update (docs/skyrim/magic/held-spells.md#when-the-spell-renews).
    var nextRenewal: Float = 0

    /// Only the aimed spell of an object launches from an update, never from the call.
    var launchesLater: Bool {
        actor == nil && payload.isConcentration && payload.delivery == .aimed
    }
}

extension MagicCoordinator.ScriptCasts: ScriptedSpellCasting {
    @discardableResult
    public func cast(_ cast: ScriptedSpellCast) -> ScriptedCastRefusal? {
        guard let spell = coordinator.caster?.spellbook.record(cast.spell) else {
            return .unknownSpell
        }
        if spell.spellType.isCarried {
            guard cast.isCombatApply else { return .permanentSpell }
            startCarried(spell, for: cast)
            return nil
        }
        guard cast.isCombatApply || coordinator.world.isLoaded(cast.source) else {
            return .sourceNotLoaded
        }
        interrupt(cast.source)
        let actor = coordinator.world.actorValueHolder(for: cast.source)
        if cast.isCombatApply {
            guard payCombatApply(spell, by: actor) else { return .insufficientMagicka }
            coordinator.world.noteSpellCast(spell.key, by: cast.source)
        }
        let run = ScriptedCastRun(
            cast: cast, spell: spell, payload: payload(of: spell, for: cast, by: actor),
            actor: actor
        )
        if run.payload.isConcentration, actor != nil || run.payload.delivery == .aimed {
            coordinator.scriptedRuns[cast.source] = run
        }
        if !run.launchesLater {
            deliver(run)
        }
        return nil
    }

    @discardableResult
    public func interrupt(_ source: ReferenceKey) -> Bool {
        coordinator.scriptedRuns.removeValue(forKey: source) != nil
    }

    public var channels: [ScriptedChannel] {
        coordinator.scriptedRuns.keys.sorted().compactMap { source in
            coordinator.scriptedRuns[source].map {
                ScriptedChannel(
                    source: source, target: $0.cast.target, payload: $0.payload, held: $0.held
                )
            }
        }
    }

    /// `DoCombatSpellApply` puts an ability or addiction on the target. Without a target only
    /// a self ability works, on the caller.
    private func startCarried(_ spell: ResolvedSpell, for cast: ScriptedSpellCast) {
        let isSelf = spell.data?.delivery == .selfTarget
        guard
            let target = cast.target ?? (isSelf ? cast.source : nil),
            let holder = coordinator.world.actorValueHolder(for: target)
        else { return }
        coordinator.carriedSpells.startAdded(spell.key, on: holder)
    }

    /// `DoCombatSpellApply` with a fire-and-forget spell that has no charge time needs the
    /// full cost and pays it. Any other spell starts for free.
    private func payCombatApply(_ spell: ResolvedSpell, by actor: ActorValueHolder?) -> Bool {
        guard
            let actor, let caster = coordinator.caster,
            spell.data?.castingType != .concentration, spell.chargeSeconds <= 0
        else { return true }
        let cost = caster.castCost(of: spell, dual: false, caster: actor)
        guard cost <= caster.pool(for: spell, caster: actor) else { return false }
        caster.pay(cost, for: spell, caster: actor)
        return true
    }

    /// The source casts when it is an actor, else the blamed actor does. With neither, the
    /// effects get no caster.
    private func payload(
        of spell: ResolvedSpell, for cast: ScriptedSpellCast, by actor: ActorValueHolder?
    ) -> SpellPayload {
        let blamed = cast.blame.flatMap(coordinator.world.actorValueHolder)
        let caster = actor?.key ?? blamed?.key
        var payload = spell.payload(caster: caster ?? cast.source)
        payload.chainEffects = coordinator.world.chainEffects(of: payload)
        payload.hasNoCaster = caster == nil
        payload.earnsSkillOnLanding = caster == .player && spell.spellType == .spell
            && !payload.isConcentration
        return payload
    }

    // MARK: - Running casts

    /// An aimed spell uses its projectile's own relaunch interval when it has one.
    private func renewalInterval(of run: ScriptedCastRun) -> Float {
        let relaunch = run.payload.delivery == .aimed
            ? coordinator.world.relaunchInterval(of: run.payload) : nil
        return relaunch ?? CasterRuntime.renewalSeconds
    }

    /// Runs every scripted concentration spell for `delta` seconds. An actor pays its cost
    /// all the time and stops at 0 magicka.
    func advance(delta: Float) {
        guard delta.isFinite, delta > 0, let caster = coordinator.caster else { return }
        for source in coordinator.scriptedRuns.keys.sorted() {
            guard var run = coordinator.scriptedRuns[source] else { continue }
            guard
                coordinator.world.isLoaded(source),
                run.actor == nil || !coordinator.world.isActorDead(source)
            else {
                interrupt(source)
                continue
            }
            if let actor = run.actor {
                let cost = caster.castCost(of: run.spell, dual: false, caster: actor) * delta
                let available = caster.pool(for: run.spell, caster: actor)
                caster.pay(min(cost, available), for: run.spell, caster: actor)
                guard cost < available else {
                    interrupt(source)
                    continue
                }
            }
            run.held += delta
            let duration = max(0, run.spell.data?.castDuration ?? 0)
            guard duration <= 0 || run.held < duration else {
                interrupt(source)
                continue
            }
            let isDue = run.held + SpellCastState.secondTolerance >= run.nextRenewal
            if isDue {
                run.nextRenewal = run.held + renewalInterval(of: run)
            }
            coordinator.scriptedRuns[source] = run
            if isDue {
                deliver(run)
            }
        }
    }
}

// MARK: - Deliveries

extension MagicCoordinator.ScriptCasts {
    private func deliver(_ run: ScriptedCastRun) {
        switch run.payload.delivery {
        case .selfTarget: deliverToSelf(run)
        case .touch: land(run.payload, on: run.cast.target ?? touched(by: run))
        case .targetActor: land(run.payload, on: run.cast.target ?? aimedActor(of: run))
        case .aimed: deliverAimed(run)
        case .targetLocation: deliverToLocation(run)
        case .unknown: return
        }
    }

    /// Effects without an area reach the named target, else the source itself. Those with
    /// one reach the actors around the source.
    private func deliverToSelf(_ run: ScriptedCastRun) {
        let direct = run.payload.keeping { $0.area == 0 }
        if !direct.entries.isEmpty {
            if let actor = run.actor, run.cast.target ?? actor.key == actor.key {
                applyToSource(direct, of: run.spell, actor: actor)
            } else if let target = run.cast.target {
                hit(direct, targets: [SpellHitTarget(key: target)], at: nil)
            }
        }
        let around = run.payload.keeping { $0.area > 0 }
        guard !around.entries.isEmpty else { return }
        // An object whose widest effect explodes spreads around the target instead.
        let centre = run.actor == nil && widestEffectExplodes(run.spell)
            ? run.cast.target ?? run.cast.source : run.cast.source
        guard let point = middle(of: centre) else { return }
        hit(around, targets: SpellHitTargeting.targets(
            of: around, landing: (point, nil),
            candidates: coordinator.world.spellHitCandidates(), excluding: around.caster
        ), at: point)
    }

    private func widestEffectExplodes(_ spell: ResolvedSpell) -> Bool {
        spell.effects.max { $0.item.area < $1.item.area }?
            .effect?.effect.data?.explosion != nil
    }

    private func applyToSource(
        _ payload: SpellPayload, of spell: ResolvedSpell, actor: ActorValueHolder
    ) {
        _ = coordinator.casterBridge.applyCastEffects(
            payload.entries, origin: (payload.sourcePlugin, payload.source),
            caster: actor.key, on: actor
        )
        if coordinator.effects?.lastApplication.landed ?? 0 > 0 {
            coordinator.casterBridge.teachLanded(payload)
        }
    }

    private func deliverAimed(_ run: ScriptedCastRun) {
        let (source, target) = (run.cast.source, run.cast.target)
        guard run.payload.isConcentration else {
            coordinator.world.fireScriptedProjectile(run.payload, from: source, toward: target)
            return
        }
        // A flame hits through its own launches.
        guard !coordinator.world.launchesFlame(run.payload) else { return }
        let aim = coordinator.world.scriptedAim(
            from: source, toward: target, within: run.spell.data?.range ?? 0
        )
        hit(run.payload, targets: SpellHitTargeting.targets(
            of: run.payload, landing: (aim.position, aim.target), candidates: aim.candidates,
            excluding: run.payload.caster
        ), at: aim.position)
    }

    /// Only the player's aim picks a place. Any other source uses its own casting point, and
    /// an NPC has no place for a projectile.
    private func deliverToLocation(_ run: ScriptedCastRun) {
        let runes = coordinator.runePlacement
        if let actor = run.actor {
            _ = runes.deliverToLocation(run.payload, spell: run.spell, caster: actor, isCast: false)
        } else {
            _ = runes.deliverAtCastingPoint(run.payload, spell: run.spell, of: run.cast.source)
        }
    }

    /// `fCombatDistance`: how far the touch of a source that is not the player reaches.
    private static let touchReach: Float = 141

    /// The actor in front of the player, or the one nearest any other source, within reach.
    private func touched(by run: ScriptedCastRun) -> ReferenceKey? {
        guard run.cast.source != .player else {
            return coordinator.world.touchTarget(of: .player)
        }
        guard let point = middle(of: run.cast.source) else { return nil }
        return coordinator.world.spellHitCandidates()
            .filter { $0.key != run.cast.source && $0.key != run.payload.caster }
            .map { (key: $0.key, distance: SpellHitTargeting.distance(from: point, to: $0)) }
            .filter { $0.distance <= Self.touchReach }
            .min { ($0.distance, $0.key) < ($1.distance, $1.key) }?.key
    }

    private func aimedActor(of run: ScriptedCastRun) -> ReferenceKey? {
        guard run.cast.source != .player else {
            return coordinator.world.targetActorAim(
                within: run.spell.data?.range ?? 0, of: run.payload
            ).target
        }
        return run.actor == nil ? nil : coordinator.world.combatTarget(of: run.cast.source)
    }

    /// Lands on `struck` with no range or sight test, and in the area around it.
    private func land(_ payload: SpellPayload, on struck: ReferenceKey?) {
        guard let struck else { return }
        let point = middle(of: struck)
        var targets = [SpellHitTarget(key: struck)]
        if let point {
            targets += SpellHitTargeting.targets(
                of: payload, landing: (point, nil),
                candidates: coordinator.world.spellHitCandidates().filter { $0.key != struck },
                excluding: payload.caster
            )
        }
        hit(payload, targets: targets, at: point)
    }

    private func hit(_ payload: SpellPayload, targets: [SpellHitTarget], at point: SIMD3<Float>?) {
        guard !targets.isEmpty else { return }
        coordinator.casterBridge.applySpellHit(
            SpellHit(payload: payload, targets: targets, impact: point)
        )
    }

    /// The middle of an actor's body, or the casting point of an object.
    private func middle(of key: ReferenceKey) -> SIMD3<Float>? {
        let body = coordinator.world.spellHitCandidates().first { $0.key == key }
        return body.map { $0.feet + SIMD3(0, 0, $0.capsule.height / 2) }
            ?? coordinator.world.castingPoint(of: key)
    }
}
