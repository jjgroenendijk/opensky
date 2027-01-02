// What Telekinesis and Grab Actor hold: loose bodies on a spring ahead of the caster, and
// a limp actor that hangs from its chest. See docs/skyrim/physics/grab.md#magic-holds.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension MagicCoordinator.HoldEffects {
    /// `Grab Actor Offset` in the vanilla actor-value table.
    static let grabActorOffsetValue: Int32 = 160

    // MARK: - Starting

    /// "Applies the Telekinesis effect to the target object." A pick that finds nothing ends
    /// the effect, and the next renewal picks again.
    func grabBodies(_ started: MagicHold) {
        emptyGrip(of: started.caster)
        let world = coordinator.world
        let ray = world.aimRay(of: started.caster)
        let targets = ray.map {
            world.bodyHolds.telekinesisTargets(
                along: $0, within: coordinator.holdSettings.telekinesisReach,
                limit: started.isDual ? MagicHoldCore.dualObjects : 1
            )
        } ?? []
        guard let ray, let first = targets.first.flatMap(world.bodyHolds.heldBody)
        else {
            endEffect(of: started)
            return
        }
        var hold = started
        hold.held = targets
        hold.pull = TelekinesisPull(
            objectDistance: simd_dot(first.position - ray.origin, ray.direction),
            least: coordinator.holdSettings.telekinesisDistanceMin
        )
        store(hold)
        setHeldFlag(MagicArchetypeRule.telekinesisActorValue, on: hold.caster, by: 1)
        noteGrab(hold, isHeld: true)
        playSound(throwing: false)
    }

    /// "Can pick up and throw selected NPC."
    func grabActor(_ started: MagicHold) {
        emptyGrip(of: started.caster)
        let aim = coordinator.world.aimedSpellTarget(
            within: MagicHoldCore.grabActorReach, for: started.caster
        )
        guard
            let target = aim.target, target != started.caster,
            conditions(of: started, holdOn: target)
        else {
            endEffect(of: started)
            return
        }
        let hang = coordinator.world.bodyHolds.hangActor(target)
        guard hang != .refused else {
            endEffect(of: started)
            return
        }
        var hold = started
        hold.held = [MagicHeldObject(target)]
        hold.isUpright = hang == .upright
        store(hold)
        setHeldFlag(MagicArchetypeRule.grabbedActorValue, on: target, by: 1)
    }

    // MARK: - Steering

    /// `hold` after one step of its spring, marked lost when nothing is left to hold.
    func steered(_ hold: MagicHold, delta: Float) -> MagicHold {
        guard let ray = coordinator.world.aimRay(of: hold.caster) else { return hold }
        switch hold.kind {
        case .telekinesis: return pulled(hold, along: ray, delta: delta)
        case .grabActor: return hung(hold, along: ray, delta: delta)
        case .guide: return hold
        }
    }

    private func pulled(_ hold: MagicHold, along ray: MagicAimRay, delta: Float) -> MagicHold {
        guard var pull = hold.pull, let first = hold.held.first else { return hold }
        var steered = hold
        pull.advance(by: delta)
        // Only the first object lets the ray pass, and only it can lose the hold.
        if
            let hit = coordinator.world.bodyHolds.nearestHit(
                along: ray, within: pull.distance, ignoring: [first.key]
            )
        {
            pull.shorten(to: hit)
        }
        steered.pull = pull
        let point = ray.origin + ray.direction * pull.pointDistance
        guard
            let body = coordinator.world.bodyHolds.heldBody(first), !body.carriesPlayer,
            !isLost(body, toward: point, by: MagicHoldSpring.spring(for: body))
        else {
            steered.isLost = true
            return steered
        }
        for object in hold.held {
            guard let body = coordinator.world.bodyHolds.heldBody(object) else { continue }
            let velocity = MagicHoldSpring.spring(for: body).velocity(
                position: body.position, velocity: body.velocity, target: point, dt: delta
            )
            coordinator.world.bodyHolds.pushBody(
                object, impulse: (velocity - body.velocity) * body.mass
            )
        }
        return steered
    }

    /// The point is `fMagicGrabActorMinDistance` along the aim, and the caster's
    /// `GrabActorOffset` straight up from there.
    private func hung(_ hold: MagicHold, along ray: MagicAimRay, delta: Float) -> MagicHold {
        guard !hold.isUpright else { return hold }
        let height = coordinator.world.actorValueHolder(for: hold.caster)
            .flatMap { coordinator.effects?.values.value(at: Self.grabActorOffsetValue, on: $0) }
        let point = ray.origin + ray.direction * coordinator.holdSettings.grabActorMinDistance
            + SIMD3(0, 0, height ?? 0)
        guard
            let target = hold.held.first, let body = coordinator.world.bodyHolds.heldBody(target),
            !isLost(body, toward: point, by: MagicHoldSpring.actor)
        else {
            var lost = hold
            lost.isLost = true
            return lost
        }
        let velocity = MagicHoldSpring.actor.velocity(
            position: body.position, velocity: body.velocity, target: point, dt: delta
        )
        coordinator.world.bodyHolds.steerHungActor(target.key, velocity: velocity)
        return hold
    }

    private func isLost(
        _ body: MagicHeldBody, toward point: SIMD3<Float>, by spring: GrabHold
    ) -> Bool {
        spring.letsGo(
            target: point, held: body.position, objectMass: body.mass,
            heaviestContact: body.heaviestContact
        )
    }

    // MARK: - Letting go

    /// Objects that are fully pulled in fly along the aim; others stop and drop.
    func letGoOfBodies(_ hold: MagicHold) {
        setHeldFlag(MagicArchetypeRule.telekinesisActorValue, on: hold.caster, by: -1)
        noteGrab(hold, isHeld: false)
        guard !hold.isLost, let pull = hold.pull else { return }
        let world = coordinator.world
        let aim = pull.isComplete ? world.aimRay(of: hold.caster)?.direction : nil
        let velocity = (aim ?? .zero) * pull.throwSpeed(isDual: hold.isDual)
        for object in hold.held {
            guard let body = world.bodyHolds.heldBody(object) else { continue }
            world.bodyHolds.pushBody(object, impulse: (velocity - body.velocity) * body.mass)
            guard aim != nil else { continue }
            playSound(throwing: true)
            if hold.caster == .player { world.bodyHolds.markThrownByPlayer(object.key) }
        }
    }

    /// Every end throws the held actor.
    func throwActor(_ hold: MagicHold) {
        guard let target = hold.held.first?.key else { return }
        setHeldFlag(MagicArchetypeRule.grabbedActorValue, on: target, by: -1)
        coordinator.world.bodyHolds.throwActor(
            target, from: hold.caster, force: coordinator.holdSettings.grabActorThrowForce
        )
    }

    private func noteGrab(_ hold: MagicHold, isHeld: Bool) {
        guard hold.caster == .player else { return }
        for key in hold.held.map(\.key) {
            coordinator.pendingCommands.append(.playerGrab(key, held: isHeld))
        }
    }

    /// Both sounds play on the player, not on the object.
    private func playSound(throwing: Bool) {
        guard let sound = coordinator.world.bodyHolds.telekinesisSound(throwing: throwing) else {
            return
        }
        coordinator.pendingCommands.append(.itemUseSound(sound, actor: .player))
    }
}
