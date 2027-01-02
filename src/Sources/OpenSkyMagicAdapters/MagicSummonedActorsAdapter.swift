import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagic
public import OpenSkyMagicInterface
import OpenSkyPlayer
public import OpenSkyProgressionInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `MagicSummonedActorsAdapter` reads from the session.
@MainActor
public protocol MagicSummonedActorsHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var combatWorld: any CombatWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magic: any MagicPort { get }
    var perception: any PerceptionPort { get }
    var perks: any PerkPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `MagicWorldAdapter`, over its own narrow host.
public struct MagicSummonedActorsAdapter {
    public let game: any MagicSummonedActorsHost
}

extension MagicSummonedActorsAdapter {
    public func perkChoices(
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        subjects: PerkEvaluationSubjects,
        seams: ConditionContext
    ) -> [PerkEntryPointChoice] {
        game.perks.choices(at: entryPoint, on: key, subjects: { _ in subjects }, seams: seams)
    }

    /// The summon faces its caster. It is placed in the caster's cell.
    public func summonActor(_ base: FormID, at aim: SummonAim, for caster: ReferenceKey)
        -> ReferenceKey?
    {
        Summoning(owner: self).summonActor(base, at: aim, for: caster)
    }

    /// The corpse gets full health and plays its get-up. It lives and joins its caster from
    /// the clip's end, or at once without a clip
    /// (docs/skyrim/magic/archetypes.md#raising-a-corpse).
    public func reanimate(_ corpse: ReferenceKey, for caster: ReferenceKey) -> Bool {
        guard
            game.actorWorld.combatActors().contains(where: { $0.key == corpse && $0.isDead }),
            let bridge = game.scripts.bridge, !game.ragdoll.isRising(corpse),
            bridge.scriptedState(of: corpse).form(ScriptedStateName.ashPile) == nil
        else { return false }
        if
            let values = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: corpse)
        {
            values.restore(.health, by: values.maximums(of: holder)[.health], on: holder)
        }
        return game.ragdoll.raiseCorpse(corpse) { _ = live(corpse, for: caster) }
            || live(corpse, for: caster)
    }

    func live(_ corpse: ReferenceKey, for caster: ReferenceKey) -> Bool {
        guard let bridge = game.scripts.bridge, bridge.resurrectActor(corpse) else { return false }
        bridge.updateScriptedState(of: corpse) {
            $0.setFlag(ScriptedStateName.deathHandled, true)
        }
        enlist(corpse, for: caster, isRaised: true)
        return true
    }

    /// The actor follows its caster and carries no anger at the player. Whom it is hostile to
    /// follows from its caster (docs/skyrim/ai/hostility.md#teammates-and-commanded-actors).
    public func enlist(
        _ actor: ReferenceKey, for caster: ReferenceKey, isRaised: Bool = false
    ) {
        guard let loop = game.combat.loop else { return }
        loop.setHostility(.neutral, on: actor)
        loop.command(actor, by: caster, isRaised: isRaised)
    }

    func summonSpot(_ base: FormID, at aim: SummonAim, for caster: ReferenceKey) -> SIMD3<Float>? {
        feet(of: caster).map { Summoning(owner: self).spot(base, at: aim, for: caster, from: $0) }
    }

    public func releaseCommandedActor(_ actor: CommandedActor) {
        game.combat.loop?.dismiss(actor.actor)
        switch actor.kind {
        case .summoned:
            let delta = game.worldState.delta(for: actor.actor)
            let location = delta?.component(ReferenceRelocation.self)?.location
                ?? delta?.component(ReferenceSpawnState.self)?.location
            game.worldState.reset(actor.actor)
            if let location {
                game.streamer.requestRebuild(of: location)
            }
        case .reanimated:
            game.ragdoll.cancelRise(of: actor.actor)
            _ = game.scripts.bridge?.killActor(actor.actor, killer: nil)
        }
    }

    /// A corpse on its way up still counts as dead, but its command does not end.
    public func isActorDead(_ key: ReferenceKey) -> Bool {
        !game.ragdoll.isRising(key) && game.combat.combatActor(key: key)?.isDead ?? false
    }

    /// No wall within `radius` of the spot, tested by a short upward sweep of a sphere
    /// of that radius resting on the spot.
    private func hasClearance(_ spot: SIMD3<Float>, radius: Float) -> Bool {
        let radius = max(radius, 1)
        let center = spot + SIMD3(0, 0, radius + 1)
        return game.combatWorld.freeDistance(
            of: center, radius: radius, along: SIMD3(0, 0, 1), upTo: 1
        ) == nil
    }

    private func yaw(of key: ReferenceKey) -> Float {
        guard key != .player else { return game.combat.meleeAttacker.facing }
        return game.actorWorld.combatActor(key: key)?.yaw ?? 0
    }

    private func footprintRadius(of key: ReferenceKey) -> Float {
        guard
            let runtime = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return 0 }
        return runtime.baseline(of: holder).footprintRadius
    }

    private func feet(of key: ReferenceKey) -> SIMD3<Float>? {
        guard key != .player else { return game.gameSession?.walkController.feetPosition }
        return game.scripts.bridge?.referenceState(for: key)?.transform.position
    }

    var shoutKnowledge: ShoutKnowledge {
        guard let state = game.scripts.bridge?.scriptedState(of: .player) else {
            return ShoutKnowledge()
        }
        var knowledge = ShoutKnowledge(equipped: state.form(ScriptedStateName.equippedShout))
        knowledge.equippedPower = state.form(ScriptedStateName.equippedPower)
        for (key, shout) in game.magic.shouts {
            if state.flag(ScriptedStateName.shout(key)) == true {
                knowledge.shouts.insert(key)
            }
            for word in shout.words.compactMap(\.word) {
                let wordKey = ReferenceKey(resolved: word.id)
                if state.flag(ScriptedStateName.wordKnown(wordKey)) == true {
                    knowledge.knownWords.insert(wordKey)
                }
                if state.flag(ScriptedStateName.wordUnlocked(wordKey)) == true {
                    knowledge.unlockedWords.insert(wordKey)
                }
            }
        }
        return knowledge
    }

    public func changeShoutKnowledge(_ change: ShoutKnowledgeChange) {
        if
            case let .unlockWord(word) = change, let bridge = game.scripts.bridge,
            bridge.scriptedState(of: .player).flag(ScriptedStateName.wordUnlocked(word)) != true
        {
            game.worldState.incrementMiscStat("Words Of Power Unlocked")
        }
        game.scripts.bridge?.updateScriptedState(of: .player) { state in
            switch change {
            case let .addShout(shout): state.setFlag(ScriptedStateName.shout(shout), true)
            case let .equip(shout):
                state.setForm(ScriptedStateName.equippedShout, shout)
                state.setForm(ScriptedStateName.equippedPower, nil)
                state.setFlag(ScriptedStateName.shoutUnequipped, nil)
            case let .equipPower(power):
                state.fillVoiceSlot(power: power)
            case .clearVoice: state.clearVoiceSlot()
            case let .teachWord(word): state.setFlag(ScriptedStateName.wordKnown(word), true)
            case let .unlockWord(word): state.setFlag(ScriptedStateName.wordUnlocked(word), true)
            }
        }
    }
}

extension MagicSummonedActorsAdapter {
    /// Places and spawns a summoned actor ahead of its caster.
    struct Summoning {
        let owner: MagicSummonedActorsAdapter
    }
}

extension MagicSummonedActorsAdapter.Summoning {
    /// The nearest free navmesh spot to the aim point in front of a self-cast summon's
    /// caster. Without a navmesh there, the summon stops short of the first wall a
    /// sphere of its radius meets on the way.
    func ahead(
        of caster: ReferenceKey, at feet: SIMD3<Float>, base: FormID,
        radii: (search: Float, largeActor: Float)
    ) -> SIMD3<Float> {
        let summonRadius = owner.game.actorValues.runtime?.baselines
            .baseline(for: .actor(base: base)).footprintRadius ?? 0
        let casterRadius = owner.footprintRadius(of: caster)
        let reach = SummonAim.reach(
            casterRadius: casterRadius, summonRadius: summonRadius, searchRadius: radii.search
        )
        let aim = SummonAim.aheadPoint(feet: feet, yaw: owner.yaw(of: caster), reach: reach)
        let large = SummonAim.usesLargeActorPathing(
            summonRadius: summonRadius, largeActorRadius: radii.largeActor
        )
        let searchReach = SummonAim.searchReach(
            casterRadius: casterRadius, summonRadius: summonRadius, searchRadius: radii.search
        )
        let spots = owner.game.streamer.navmeshSpots(
            near: aim,
            within: searchReach,
            largeActor: large
        )
        if let spot = SummonAim.freeSpot(
            among: spots, from: feet, reach: searchReach,
            accepts: { spot in
                guard owner.hasClearance(spot, radius: summonRadius) else { return false }
                let query = NavigationPathQuery(
                    start: feet, target: spot, capsuleRadius: summonRadius, largeActor: large
                )
                if case .path = owner.game.streamer.findPath(query) {
                    return true
                }
                return false
            }
        ) {
            return spot
        }
        return SummonAim.standingPoint(from: feet, toward: aim, summonRadius: summonRadius) {
            owner.game.combatWorld.freeDistance(of: $0, radius: $1, along: $2, upTo: $3)
        }
    }

    func spot(
        _ base: FormID, at aim: SummonAim, for caster: ReferenceKey, from origin: SIMD3<Float>
    ) -> SIMD3<Float> {
        switch aim {
        case let .point(point): point
        case let .ahead(searchRadius, largeActorRadius):
            ahead(
                of: caster, at: origin, base: base,
                radii: (search: searchRadius, largeActor: largeActorRadius)
            )
        }
    }

    /// The summon faces its caster. It is placed in the caster's cell.
    func summonActor(_ base: FormID, at aim: SummonAim, for caster: ReferenceKey)
        -> ReferenceKey?
    {
        let streamer = owner.game.streamer
        guard
            let origin = owner.feet(of: caster),
            let location = caster == .player
            ? streamer.currentCellLocation : streamer.cellLocation(of: caster)
        else { return nil }
        let position = spot(base, at: aim, for: caster, from: origin)
        let toward = origin - position
        let heading = simd_length(toward) > 1 ? atan2(toward.x, toward.y) : 0
        let placement = PlacedReference.Placement(
            position: position, rotation: SIMD3(0, 0, heading)
        )
        let spawn = ReferenceSpawnState(
            base: base, location: location, worldspace: streamer.residentWorldspace,
            placement: placement
        )
        let key = owner.game.worldState.allocateGeneratedKey()
        owner.game.worldState.set(spawn, for: key, in: location)
        streamer.requestRebuild(of: location)
        owner.enlist(key, for: caster)
        owner.game.perception.runtime?.noteSummon(by: caster, at: position)
        return key
    }
}
