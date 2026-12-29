// Target-location casts and runes: the cast lands where the caster aims, or waits there
// as a rune until a hostile actor comes near. The rules live in `RuneCore`.
// See docs/skyrim/magic/spell-delivery.md.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface

extension MagicCoordinator.RunePlacement {
    /// Only the player's aim picks a place. An NPC's cast lands at its own casting point, or
    /// fails when it has a projectile. `isCast` is false for a script, whose failure is silent.
    func deliverToLocation(
        _ payload: SpellPayload, spell: ResolvedSpell, caster: ActorValueHolder,
        isCast: Bool = true
    ) -> Int {
        guard caster.key == .player else {
            if
                payload.projectile == nil,
                let stored = deliverAtCastingPoint(payload, spell: spell, of: caster.key)
            {
                return stored
            }
            if isCast {
                failCast(spell, caster: caster)
            }
            return 0
        }
        let reach = targetLocationReach(of: spell, caster: caster.key)
        var aim = coordinator.world.aimedLocationTarget(within: reach, of: payload)
        guard aim.hitSomething || payload.projectile == nil else {
            if isCast {
                failCast(spell, caster: caster)
            }
            return 0
        }
        if
            spell.snapsToNavmesh,
            let snapped = coordinator.world.navmeshPoint(
                near: aim.position, within: RuneCore.navmeshSnapRadius
            )
        {
            aim = SpellAim(target: aim.target, position: snapped, candidates: aim.candidates)
        }
        return land(payload, at: aim)
    }

    /// Lands at the casting point of `source`, or at the navmesh nearest it when the spell
    /// asks for that. Nil when there is no such place.
    func deliverAtCastingPoint(
        _ payload: SpellPayload, spell: ResolvedSpell, of source: ReferenceKey
    ) -> Int? {
        guard var point = coordinator.world.castingPoint(of: source) else { return nil }
        if spell.snapsToNavmesh {
            guard
                let snapped = coordinator.world.navmeshPoint(
                    near: point, within: RuneCore.navmeshSnapRadius
                )
            else { return nil }
            point = snapped
        }
        return land(payload, at: SpellAim(
            position: point, candidates: coordinator.world.spellHitCandidates()
        ))
    }

    /// `payload` at `aim`: a rune waits there, anything else applies now.
    @discardableResult
    func land(_ payload: SpellPayload, at aim: SpellAim) -> Int {
        if isRune(payload) {
            var rune = numbered(PlacedRune(
                payload: payload, position: aim.position, body: body(of: payload)
            ))
            rune.cell = coordinator.world.runeCell(at: aim.position)
            coordinator.runeState.runes = RuneCore.placing(
                rune,
                in: coordinator.runeState.runes,
                settings: coordinator.rules.runes,
                playerLimit: playerRuneLimit()
            )
            return 0
        }
        if summons(payload) {
            // The effect runs on the caster; the creature appears at the aim point.
            coordinator.summonPoints[payload.caster] = aim.position
            return coordinator.casterBridge.applySpellHit(SpellHit(
                payload: payload, targets: [SpellHitTarget(key: payload.caster)],
                impact: aim.position
            )).storedCount
        }
        let targets = SpellHitTargeting.targets(
            of: payload, landing: (aim.position, aim.target), candidates: aim.candidates,
            excluding: payload.caster
        )
        guard !targets.isEmpty else { return 0 }
        return coordinator.casterBridge.applySpellHit(SpellHit(
            payload: payload,
            targets: targets,
            impact: aim.position
        ))
        .storedCount
    }

    func numbered(_ rune: PlacedRune) -> PlacedRune {
        coordinator.runeState.placedRunes += 1
        var rune = rune
        rune.number = coordinator.runeState.placedRunes
        return rune
    }

    func body(of payload: SpellPayload) -> RuneBody {
        var body = coordinator.world.runeBody(of: payload)
        body.proximity = RuneCore.proximity(
            body.proximity, outdoors: coordinator.world.isOutdoors,
            settings: coordinator.rules.runes
        )
        return body
    }

    /// Marks each rune that `touch` meets, which goes off on its next step.
    func touch(_ touch: RuneTouch) {
        for index in coordinator.runeState.runes.indices {
            let rune = coordinator.runeState.runes[index]
            if touch.meets(rune.position, radius: rune.body.collisionRadius) {
                coordinator.runeState.runes[index].isTouched = true
            }
        }
    }

    /// Removes the runes of unloaded cells, then sets off every rune an actor came near or
    /// a spell touched, oldest first.
    func advanceRunes(delta: Float) {
        runeSaves.restoreIfChanged()
        defer { runeSaves.keep() }
        removeUnloaded()
        guard !coordinator.runeState.runes.isEmpty else { return }
        let step = delta.isFinite ? max(delta, 0) : 0
        var triggers: [ReferenceKey: [MeleeTarget]] = [:]
        var waiting: [PlacedRune] = []
        var fired: [PlacedRune] = []
        let seconds = coordinator.rules.runes.fuseSeconds
        let casterMay = coordinator.rules.runes.casterCanTrigger != 0
        for var rune in coordinator.runeState.runes {
            rune.age += step
            let caster = rune.payload.caster
            let near = triggers[caster] ?? coordinator.world.runeTriggers(for: caster)
                +
                (casterMay ? coordinator.world.spellHitCandidates()
                    .filter { $0.key == caster } : [])
            triggers[caster] = near
            for target in RuneCore.nearby(rune, among: near, settings: coordinator.rules.runes)
                where !rune.fuse.isBurning
            {
                rune.fuse.notice(target.key, burning: seconds, playerRoll: playerSetsOffMine)
            }
            if rune.fuse.burn(step) || rune.isTouched {
                fired.append(rune)
            } else {
                waiting.append(rune)
            }
        }
        coordinator.runeState.runes = waiting
        for rune in fired {
            detonate(rune)
        }
    }

    private func removeUnloaded() {
        coordinator.runeState.runes = coordinator.runeState.runes.compactMap { rune in
            guard let cell = rune.cell else { return rune }
            var rune = rune
            let isLoaded = coordinator.world.isCellLoaded(cell)
            guard isLoaded || !rune.sawItsCell else { return nil }
            rune.sawItsCell = isLoaded
            return rune
        }
    }

    /// Every rune waiting on the ground, for the renderer.
    var markers: [RuneMarker] {
        coordinator.runeState.runes.map {
            RuneMarker(
                position: $0.position,
                projectile: $0.payload.projectile,
                isLit: $0.fuse.isLit,
                number: $0.number
            )
        }
    }

    /// The readout line: placed runes against the player's limit, how many burn a fuse,
    /// and how many went off.
    var runeText: String {
        let state = coordinator.runeState
        let mine = state.runes.count { $0.payload.caster == .player }
        let burning = state.runes.count(where: \.fuse.isBurning)
        let limit = coordinator.rules.runes.maximumPlayerRunes
        return "Runes: \(mine) of \(limit) placed by the player, "
            + "\(state.runes.count - mine) by others, \(burning) burning, "
            + "\(state.detonatedRunes) went off"
    }

    /// `iMaxPlayerRunes` through perk entry point 19, Modify Max Placeable Mines.
    func playerRuneLimit() -> Float {
        coordinator.world.perkModified(
            Float(coordinator.rules.runes.maximumPlayerRunes), at: .modMaxPlaceableMines,
            on: .player, subjects: PerkEvaluationSubjects(owner: .player),
            seams: ConditionContext()
        )
    }

    /// The player's roll against Calculate Mine Explode Chance, from 100.
    private func playerSetsOffMine() -> Bool {
        let chance = coordinator.world.perkModified(
            100, at: .calculateMineExplodeChance, on: .player,
            subjects: PerkEvaluationSubjects(owner: .player), seams: ConditionContext()
        )
        return MineFuse.playerPasses(chance: chance, roll: coordinator.mineRoll())
    }

    private func detonate(_ rune: PlacedRune) {
        let world = coordinator.world
        let targets = RuneCore.struck(
            by: rune, among: world.spellHitCandidates().filter { !world.isGhost($0.key) }
        )
        if !targets.isEmpty {
            coordinator.casterBridge.applySpellHit(SpellHit(
                payload: rune.payload,
                targets: targets,
                impact: rune.position
            ))
        }
        coordinator.runeState.detonatedRunes += 1
        coordinator.pendingCommands.append(.detonateRune(rune.payload, at: rune.position))
    }

    /// A target-location cast with a projectile whose ray hit nothing: no rune, the cast
    /// ends, and the failure sound plays at the caster, with an empty message.
    private func failCast(_ spell: ResolvedSpell, caster: ActorValueHolder) {
        coordinator.caster?.interruptCasts(on: caster)
        playFailSound(shout: spell.spellType == .voice, on: caster.key)
    }

    func playFailSound(shout: Bool, on caster: ReferenceKey) {
        guard let sound = coordinator.world.castFailSound(shout: shout) else { return }
        coordinator.pendingCommands.append(.itemUseSound(sound, actor: caster))
    }

    /// `SPIT` range through entry point 88, as Rune Master's "five times farther".
    private func targetLocationReach(of spell: ResolvedSpell, caster: ReferenceKey) -> Float {
        let range = spell.data?.range ?? 0
        guard let spells = coordinator.caster?.spellbook.spells
        else { return RuneCore.reach(range: range) }
        var seams = ConditionContext()
        seams[resolution: SpellEvaluationResolution.self] = SpellEvaluationResolution(spell: spell)
        let subjects = PerkEvaluationSubjects(owner: caster)
            .binding(.spell, to: spells.conditionSubject(of: spell))
        return RuneCore.reach(range: coordinator.world.perkModified(
            range, at: .modSpellRangeTargetLoc, on: caster, subjects: subjects, seams: seams
        ))
    }

    private func summons(_ payload: SpellPayload) -> Bool {
        guard let store = coordinator.effects?.effects else { return false }
        return payload.entries.contains { entry in
            store.resolve(entry.effect, fromPlugin: payload.sourcePlugin)?.effect.data?
                .archetype == .summonCreature
        }
    }

    private func isRune(_ payload: SpellPayload) -> Bool {
        guard
            let store = coordinator.effects?.effects,
            let keyword = coordinator.world.keyword(editorID: RuneCore.keyword)
        else { return false }
        return RuneCore.isRune(payload, store: store, keyword: keyword)
    }
}
