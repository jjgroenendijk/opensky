// How a spell that a script casts leaves its source and where it aims
// (docs/skyrim/scripting/papyrus-spell-natives.md#how-an-aimed-spell-is-aimed).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension MagicSpellDeliveryAdapter {
    var scripted: ScriptedAiming {
        ScriptedAiming(owner: self)
    }

    struct ScriptedAiming {
        let owner: MagicSpellDeliveryAdapter
    }
}

extension MagicSpellDeliveryAdapter.ScriptedAiming {
    private var game: any MagicSpellDeliveryHost {
        owner.game
    }

    func isLoaded(_ key: ReferenceKey) -> Bool {
        key == .player || game.streamer.referenceEntry(key: key) != nil
            || game.actorWorld.combatActor(key: key) != nil
    }

    func castingPoint(of key: ReferenceKey) -> SIMD3<Float>? {
        if key == .player {
            return game.gameSession.map { owner.playerHand(feet: $0.walkController.feetPosition) }
        }
        guard let eye = owner.actorCastOrigin(of: key) else {
            return game.aiWorld.shoutAimPoint(of: key)
        }
        let scale = game.streamer.referenceEntry(key: key)?.placedActor?.scale ?? 1
        return MagicCastNode.launch(
            bones: game.effectsWorld.effectBones(of: key), aimsFromNode: false,
            feet: eye - SIMD3(0, 0, PlayerCapsule.standard.eyeHeight * scale),
            height: PlayerCapsule.standard.height * scale
        ).origin
    }

    func fire(
        _ payload: SpellPayload, from source: ReferenceKey, toward target: ReferenceKey?
    ) -> Bool {
        guard
            let runtime = game.combat.archery,
            let profile = owner.launchProfile(of: payload),
            let shooter = shooter(source, toward: target, casting: payload, flying: profile)
        else { return false }
        return runtime.projectiles.fire(
            ProjectileShot.spell(profile: profile, payload: payload), from: shooter
        ) != nil
    }

    /// The player shoots along the player's own facing, and an NPC in combat along its combat
    /// aim. Any other source aims at the target, or along its facing without one.
    func shooter(
        _ source: ReferenceKey, toward target: ReferenceKey?, casting payload: SpellPayload,
        flying profile: ProjectileProfile
    ) -> ProjectileShooter? {
        guard source != .player else { return owner.spellShooter(of: payload, from: source) }
        if isFighting(source), let shooter = owner.spellShooter(of: payload, from: source) {
            return owner.aimed(shooter, casting: payload, flying: profile)
        }
        guard
            let origin = castingPoint(of: source),
            let aim = target.flatMap({ aim(from: origin, at: $0, flying: profile) })
            ?? facing(of: source)
        else { return nil }
        return ProjectileShooter(
            key: source, origin: origin, aim: aim, isFirstPerson: false,
            location: game.streamer.cellLocation(of: source)
        )
    }

    func aim(
        from source: ReferenceKey, toward target: ReferenceKey?, within range: Float
    ) -> SpellAim {
        guard source != .player, !isFighting(source) else {
            return owner.aimedSpellTarget(within: range, for: source)
        }
        guard
            let origin = castingPoint(of: source),
            let direction = target.flatMap({ straightAim(from: origin, at: $0) })
            ?? facing(of: source)
        else { return .none }
        return MagicSpellDeliveryAdapter.Aiming(owner: owner).ray(
            from: origin, reaching: direction * owner.castReach(within: range),
            by: source, landsAtFeet: false
        )
    }

    private func isFighting(_ source: ReferenceKey) -> Bool {
        game.combat.loop?.combatTarget(of: source) != nil
    }

    /// At the upper body of the target, ahead of it by its speed.
    private func aim(
        from origin: SIMD3<Float>, at target: ReferenceKey, flying profile: ProjectileProfile
    ) -> SIMD3<Float>? {
        guard let point = game.aiWorld.shoutAimPoint(of: target) else { return nil }
        return game.combat.archery?.projectiles.npcSpellAim(NPCSpellAim(
            origin: origin, point: point, velocity: velocity(of: target), profile: profile,
            isNoisy: false
        )) ?? straightAim(from: origin, at: target)
    }

    private func velocity(of target: ReferenceKey) -> SIMD3<Float> {
        guard target == .player else {
            return game.streamer.npcMovement.motionFacts()[target]?.velocity ?? .zero
        }
        guard let status = game.gameSession?.locomotion.status else { return .zero }
        return SIMD3(
            status.horizontalVelocity.x, status.horizontalVelocity.y, status.verticalVelocity
        )
    }

    private func straightAim(
        from origin: SIMD3<Float>, at target: ReferenceKey
    ) -> SIMD3<Float>? {
        guard let point = game.aiWorld.shoutAimPoint(of: target), point != origin else {
            return nil
        }
        return simd_normalize(point - origin)
    }

    private func facing(of source: ReferenceKey) -> SIMD3<Float>? {
        let heading = game.actorWorld.combatActor(key: source)?.heading
            ?? game.scripts.bridge?.referenceState(for: source)?.transform.rotation.z
        return heading.map(ProjectileShooter.headingAim)
    }
}
