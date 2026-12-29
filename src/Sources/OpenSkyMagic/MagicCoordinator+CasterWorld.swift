// The world the caster runtime casts in: skill use, effects, projectiles and aim.

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyWorldState
import simd

extension MagicCoordinator.CasterBridge {
    var castingGameDay: Int32 {
        MagicCore.gameDay(coordinator.world.gameDaysPassed)
    }

    func castsFromFlyingMount(key: ReferenceKey) -> Bool {
        coordinator.world.isOnFlyingMount(key)
    }

    var playerHoldsSomething: Bool {
        coordinator.holdEffects.playerHoldsSomething
    }

    @discardableResult
    func reportSkillUse(_ use: SkillUseEvent) -> Float {
        coordinator.world.reportSkillUse(use)
    }

    func applyCastEffects(
        _ entries: [MagicItemEffect],
        origin: (plugin: String, source: ActiveEffectSource),
        caster: ReferenceKey,
        on target: ActorValueHolder
    ) -> Int {
        let (pluginName, source) = origin
        let scaled = source.kind == .spell
            ? coordinator.perkEffects.perkScaled(
                entries,
                of: source.record,
                caster: caster,
                on: target.key
            )
            : entries
        let isDualCast = coordinator.caster?.isApplyingDualCast == true
        let held = source.kind == .spell
            ? coordinator.heldCasts.cast(ofSpell: source.record, by: caster) : nil
        let stored = coordinator.withEffects { runtime in
            runtime.application.isDualCast = isDualCast
            runtime.application.held = held
            defer { runtime.application = MagicApplicationContext() }
            return runtime.apply(
                scaled, fromPlugin: pluginName, source: source, caster: caster, on: target
            )
        }
        showOnCaster(scaled, origin: origin, isDualCast: isDualCast, caster: target.key)
        return stored?.count ?? 0
    }

    @discardableResult
    func fireSpellProjectile(_ payload: SpellPayload) -> Bool {
        coordinator.world.fireSpellProjectile(payload)
    }

    func chainEffects(of payload: SpellPayload) -> Set<FormID> {
        coordinator.world.chainEffects(of: payload)
    }

    func launchesFlame(_ payload: SpellPayload) -> Bool {
        coordinator.world.launchesFlame(payload)
    }

    func relaunchInterval(of payload: SpellPayload) -> Float? {
        coordinator.world.relaunchInterval(of: payload)
    }

    func aimedSpellTarget(within range: Float, for caster: ReferenceKey) -> SpellAim {
        coordinator.world.aimedSpellTarget(within: range, for: caster)
    }

    func handAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        coordinator.world.handAim(within: range, of: payload)
    }

    func targetActorAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        coordinator.world.targetActorAim(within: range, of: payload)
    }

    func touchTarget(of caster: ReferenceKey) -> ReferenceKey? {
        coordinator.world.touchTarget(of: caster)
    }

    /// Casting breaks the caster's invisibility, unless the spell itself has an Invisibility
    /// effect. The wiki says only the player's casts count as a story event.
    func spellWasCast(_ spell: ReferenceKey, by caster: ReferenceKey) {
        coordinator.world.noteSpellCast(spell, by: caster)
        useUpScroll(spell, by: caster)
        let conceals = coordinator.caster?.spellbook.spells.spell(key: spell)?.effects
            .contains { $0.effect?.effect.data?.archetype == .invisibility } ?? false
        if !conceals {
            coordinator.archetypeActions.breakConcealment(of: caster)
        }
        if
            caster == .player,
            let type = coordinator.caster?.spellbook.spells.spell(key: spell)?.spellType,
            MagicCoordinator.countsForFavoriteSpell(type)
        {
            coordinator.noteFavoriteUse(.spell, of: spell)
        }
        if
            caster == .player, let cast = coordinator.caster?.spellbook.spells.spell(key: spell),
            cast.spellType == .spell, let delivery = cast.data?.delivery
        {
            coordinator.pendingCommands.append(.playerCast(delivery))
        }
        if caster == .player {
            startCastModifier(of: spell)
        }
        guard caster == .player, let storyEvents = coordinator.storyEvents else { return }
        storyEvents.reportStoryEvent(.castMagic(
            caster: caster,
            target: aimedSpellTarget(within: 0, for: caster).target,
            location: nil,
            spell: StoryEventData.form(of: spell)
        ))
    }

    func spellHitCandidates() -> [MeleeTarget] {
        coordinator.world.spellHitCandidates()
    }

    /// A projectile hit and a direct cast take this one path, so the effects
    /// readout's tally counts both.
    @discardableResult
    func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        let holders = residentHolders(of: hit.targets)
        let held = coordinator.heldCasts.cast(of: hit.payload)
        guard
            let report = coordinator.withEffects({ runtime in
                runtime.application.isDualCast = hit.payload.isDualCast
                runtime.application.held = held
                defer { runtime.application = MagicApplicationContext() }
                return SpellHitApplication
                    .apply(
                        hit, holders: holders, using: &runtime,
                        defences: coordinator.wardShields.spellHitDefences()
                    ) { entries, target in
                        coordinator.perkEffects.perkScaled(
                            entries, of: hit.payload.spell, caster: hit.payload.caster, on: target
                        )
                    }
            })
        else { return .none }
        if report.landedCount > 0 {
            teachLanded(hit.payload)
        }
        coordinator.wardShields.breakWards(report.brokenWards)
        if hit.payload.caster == .player {
            PlayerRefusalNotices(coordinator: coordinator)
                .note(report.refusals, of: hit.payload, holders: holders)
        }
        for wardHit in report.wardHits {
            coordinator.pendingCommands.append(
                .wardHit(wardHit, caster: hit.payload.caster, spell: hit.payload.spell)
            )
        }
        if !hit.targets.isEmpty, let store = coordinator.effects?.effects {
            var event = SpellHitEvent(hit: hit, links: store.hitEffectLinks(of: hit.payload))
            event.unseen = report.unseen
            coordinator.pendingCommands.append(.spellHit(event))
        }
        return report
    }

    /// The skill use of a scripted cast, once an effect of it landed.
    func teachLanded(_ payload: SpellPayload) {
        guard
            payload.earnsSkillOnLanding,
            let spell = coordinator.caster?.spellbook.record(payload.spell)
        else { return }
        reportSkillUses(of: spell, amount: Float(spell.cost.cost), caster: .player)
    }

    /// The holder of each target still resident. A target that left is absent.
    func residentHolders(of targets: [SpellHitTarget]) -> [ReferenceKey: ActorValueHolder] {
        var holders: [ReferenceKey: ActorValueHolder] = [:]
        for target in targets {
            holders[target.key] = coordinator.world.actorValueHolder(for: target.key)
        }
        return holders
    }

    /// Each call below has a protocol default, so without it the default answers.
    func spellLanded(_ payload: SpellPayload, at point: SIMD3<Float>) {
        coordinator.worldArchetypeActions.spellLanded(payload, at: point)
    }

    func deliverToLocation(
        _ payload: SpellPayload, spell: ResolvedSpell, caster: ActorValueHolder
    ) -> Int {
        coordinator.runePlacement.deliverToLocation(payload, spell: spell, caster: caster)
    }
}

/// Notices for the player's spell that a named target refused, such as a resisted one.
struct PlayerRefusalNotices {
    let coordinator: MagicCoordinator

    /// The player's spell refused by a named target: the game's notice for each.
    func note(
        _ refusals: [SpellTargetRefusal], of payload: SpellPayload,
        holders: [ReferenceKey: ActorValueHolder]
    ) {
        let spell = coordinator.caster?.spellbook.spells.spell(key: payload.spell)
        let isTouch = spell?.data?.delivery == .touch && spell?.spellType == .spell
        for refusal in refusals where refusal.target != .player {
            guard
                let holder = holders[refusal.target],
                let name = coordinator.world.displayName(of: holder)
            else { continue }
            let lines = MagicHitNoticeText.notices(
                for: refusal, names: (name, payload.name),
                isTouch: isTouch, texts: coordinator.texts.hitNotices
            )
            for line in lines {
                coordinator.pendingCommands.append(.notice(line))
            }
        }
    }
}
