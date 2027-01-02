// Summon Creature and Reanimate: the session places or raises the actor, the coordinator
// keeps who commands whom, and the end of the effect sends the actor away. Entry point
// 68 sets how many a caster commands; entry point 53 picks a spell for a reanimated
// actor. The rules live in `SummonCore`. See docs/skyrim/magic/archetypes.md.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyProgressionInterface

extension MagicCoordinator.SummonCommands {
    func performCommanding(_ action: MagicWorldAction) {
        switch action.phase {
        case .began where action.archetype == .summon: summon(action)
        case .began: reanimate(action)
        case .ended: release(action)
        }
    }

    /// How many actors the caster of `actor` may command at once. Twin Souls tests the
    /// keywords of the spell that brought `actor`, so that spell is bound.
    func commandLimit(for actor: CommandedActor) -> Int {
        var subjects = PerkEvaluationSubjects(owner: actor.caster)
        var seams = ConditionContext()
        if let spell = spell(behind: actor) {
            subjects = subjects.binding(.spell, to: spell.subject)
            seams = spell.seams
        }
        let limit = coordinator.world.perkModified(
            SummonCore.baseCommandLimit, at: .modCommandedActorLimit, on: actor.caster,
            subjects: subjects, seams: seams
        )
        return limit.isFinite ? max(1, Int(limit.rounded())) : 1
    }

    /// The spell or scroll whose running effect holds `actor`.
    private func spell(
        behind actor: CommandedActor
    ) -> (subject: ConditionFormSubject, seams: ConditionContext)? {
        guard let effect = effect(behind: actor) else { return nil }
        return coordinator.perkEffects.spellSubject(effect.source.record)
    }

    /// "On death, the creature automatically fades out": a fallen actor ends its effect,
    /// and the end sends it away.
    func advanceCommanded(delta: Float) {
        rejoinLoaded()
        dropAbsentSouls()
        let raising = Set(coordinator.loadedBonds.toRaise.map(\.actor))
        for actor in coordinator.commanded
            where !raising.contains(actor.actor) && coordinator.world.isActorDead(actor.actor)
        {
            dispel(actor.sequence, on: actor.holder)
        }
        let step = delta.isFinite ? max(delta, 0) : 0
        advancePortals(by: step)
        coordinator.arrivalClips.advance(
            start: coordinator.world.startSummonClip(of:),
            isTaken: coordinator.world.tookSummonClip(_:)
        )
        coordinator.fadingSummons = coordinator.fadingSummons.map { ($0.actor, $0.seconds - step) }
        for gone in coordinator.fadingSummons where gone.seconds <= 0 {
            coordinator.world.releaseCommandedActor(gone.actor)
        }
        coordinator.fadingSummons.removeAll { $0.seconds <= 0 }
    }

    /// A loaded summon dies and fades for `fSummonedCreatureFadeOutSeconds` before it goes.
    /// One that is not loaded goes at once, and a raised corpse falls at once
    /// (docs/skyrim/magic/archetypes.md#the-end-of-a-summon).
    func send(_ actor: CommandedActor) {
        coordinator.arrivalClips.end(actor.actor)
        guard
            actor.kind == .summoned, coordinator.world.endSummon(actor.actor),
            coordinator.rules.summons.fadeOutSeconds > 0
        else {
            coordinator.world.releaseCommandedActor(actor)
            return
        }
        coordinator.fadingSummons.append((actor, coordinator.rules.summons.fadeOutSeconds))
    }

    /// How far each dismissed summon has faded, 0 to 1, over `fSummonedCreatureFadeOutSeconds`.
    var summonFades: [ReferenceKey: Float] {
        let total = coordinator.rules.summons.fadeOutSeconds
        guard total > 0 else { return [:] }
        return coordinator.fadingSummons.reduce(into: [:]) { fades, entry in
            fades[entry.actor.actor] = min(max(1 - entry.seconds / total, 0), 1)
        }
    }

    private func summon(_ action: MagicWorldAction) {
        let caster = action.caster ?? action.target.key
        let aim = coordinator.summonPoints.removeValue(forKey: caster).map(SummonAim.point)
            ?? .ahead(
                searchRadius: coordinator.rules.summons.searchRadius,
                largeActorRadius: coordinator.rules.summons.largeActorRadius
            )
        guard
            let item = coordinator.associatedItem(of: action.effect),
            let base = coordinator.effects?.effects.loadOrderFormID(item)
        else { return }
        if let spot = coordinator.world.summonSpot(base, at: aim, for: caster) {
            let kept = KeptSummonPortal(
                holder: action.target.key, sequence: action.sequence, spot: spot
            )
            let arrival = SummonArrival(base: base, spot: spot, caster: caster)
            if open(kept, for: action.effect, arrival: arrival, waited: 0) {
                coordinator.world.keepPortal(kept, isOpen: true)
                return
            }
        }
        guard let actor = coordinator.world.summonActor(base, at: aim, for: caster) else { return }
        welcome(CommandedActor(
            actor: actor, caster: caster, kind: .summoned, holder: action.target.key,
            sequence: action.sequence
        ))
    }

    private func welcome(_ summon: CommandedActor) {
        command(summon)
        coordinator.arrivalClips.begin(summon.actor)
    }

    /// Shows the portal of a summon effect. False for an effect whose art draws nothing.
    func open(
        _ kept: KeptSummonPortal, for effect: ReferenceKey, arrival: SummonArrival?,
        waited: Float
    ) -> Bool {
        guard
            let art = coordinator.effects?.effects.summonArt(of: effect),
            let artID = coordinator.world.openSummonPortal(
                SummonPortalArt(art: art.art, plugin: art.plugin), at: kept.spot
            )
        else { return false }
        coordinator.summonPortals.append(SummonPortal(
            artID: artID, holder: kept.holder, sequence: kept.sequence, spot: kept.spot,
            arrival: arrival, waited: waited
        ))
        return true
    }

    private func advancePortals(by seconds: Float) {
        let world = coordinator.world
        var open: [SummonPortal] = []
        var arrived: [(portal: SummonPortal, arrival: SummonArrival)] = []
        for var portal in coordinator.summonPortals {
            let step = portal.advance(
                by: seconds, events: world.summonPortalEvents(portal.artID)
            )
            if let arrival = step.arrival {
                arrived.append((portal, arrival))
            }
            if step.closes, portal.arrival == nil {
                world.closeSummonPortal(portal.artID)
                world.keepPortal(portal.kept, isOpen: false)
            } else {
                open.append(portal)
            }
        }
        // Stored first: a creature that comes may end the effect of another portal.
        coordinator.summonPortals = open
        for (portal, arrival) in arrived {
            letIn(arrival, through: portal)
        }
    }

    /// Without its caster no creature comes, and the effect ends.
    private func letIn(_ arrival: SummonArrival, through portal: SummonPortal) {
        guard
            let actor = coordinator.world.summonActor(
                arrival.base, at: .point(arrival.spot), for: arrival.caster
            )
        else {
            dispel(portal.sequence, on: portal.holder)
            return
        }
        welcome(CommandedActor(
            actor: actor, caster: arrival.caster, kind: .summoned, holder: portal.holder,
            sequence: portal.sequence
        ))
    }

    /// A target that is not dead ends the effect at once.
    private func reanimate(_ action: MagicWorldAction) {
        let corpse = action.target.key
        let caster = action.caster ?? .player
        guard coordinator.world.reanimate(corpse, for: caster) else {
            dispel(action.sequence, on: corpse)
            return
        }
        command(CommandedActor(
            actor: corpse, caster: caster, kind: .reanimated, holder: corpse,
            sequence: action.sequence
        ))
        applyReanimateSpell(caster: caster, on: corpse)
    }

    /// Dark Souls: the caster's chosen spell lands on the actor it raised.
    private func applyReanimateSpell(caster: ReferenceKey, on actor: ReferenceKey) {
        guard
            let spell = coordinator.world.perkChoices(
                at: .applyReanimateSpell, on: caster,
                subjects: PerkEvaluationSubjects(owner: caster, target: actor),
                seams: ConditionContext()
            ).lazy.compactMap(\.spell).first
        else { return }
        coordinator.casterBridge.applySpellHit(SpellHit(
            payload: spell.payload(caster: caster), targets: [SpellHitTarget(key: actor)]
        ))
    }

    private func effect(behind actor: CommandedActor) -> ActiveEffect? {
        guard let holder = coordinator.world.actorValueHolder(for: actor.holder) else { return nil }
        return coordinator.effects?.active(on: holder).first { $0.sequence == actor.sequence }
    }

    /// Past the limit the caster's oldest actor goes, and the effect that held it ends.
    private func command(_ actor: CommandedActor) {
        let outcome = SummonCore.commanding(
            actor, in: coordinator.commanded, limit: commandLimit(for: actor),
            age: { effect(behind: $0)?.elapsed }
        )
        coordinator.commanded = outcome.kept
        for old in outcome.released {
            send(old)
            dispel(old.sequence, on: old.holder)
        }
    }

    private func release(_ action: MagicWorldAction) {
        for index in coordinator.summonPortals.indices {
            let portal = coordinator.summonPortals[index]
            guard portal.holder == action.target.key, portal.sequence == action.sequence
            else { continue }
            coordinator.summonPortals[index].effectEnded()
        }
        guard let index = SummonCore.ending(
            action.sequence,
            on: action.target.key,
            in: coordinator.commanded
        )
        else { return }
        send(coordinator.commanded.remove(at: index))
    }

    private func dispel(_ sequence: UInt64, on key: ReferenceKey) {
        guard let holder = coordinator.world.actorValueHolder(for: key) else { return }
        coordinator.withEffects { $0.dispel(on: holder) { $0.sequence == sequence } }
    }
}
