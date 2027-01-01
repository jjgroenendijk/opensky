// The attacks of a UseWeapon package, made outside a fight: the weapon comes out, the actor
// turns, and each swing or shot counts at its hit
// (docs/skyrim/ai/use-weapon-procedure.md#attacks).

import OpenSkyActorsInterface
import OpenSkyBehavior
public import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

/// Where one actor is in the attack its package asked for.
nonisolated struct ScriptedAttack: Equatable, Sendable {
    enum Phase: Equatable {
        /// Turns to the target until the attack may start.
        case ready
        case swinging(seconds: Float)
        case drawing(seconds: Float, isDrawn: Bool)
        /// The string is let go, and the arrow leaves with the animation.
        case loosing(seconds: Float)
    }

    /// An attack whose animation takes longer is made again.
    static let longestSeconds: Float = 10
    static let drawSeconds: Float = 2
    static let meleeTolerance: Float = 35 * .pi / 180
    static let bowTolerance: Float = 5 * .pi / 180
    static let blockCone: Float = 10 * .pi / 180
    static let nearBlockCone: Float = 90 * .pi / 180
    static let nearBlockDistance: Float = 250

    var use: WeaponUse
    var phase = Phase.ready
    /// The event that started this phase, which the animation may refuse.
    var sentEvent: String?
    /// The package waits for an attack. The next one is not started before it asks again.
    var isAsked = false
    var isCounted = false
    /// The swing under way still lands its hit frames, also after it counted.
    var landsHits = false

    mutating func count() {
        phase = .ready
        isAsked = false
        isCounted = true
    }

    /// The phase after one more step; an animation that takes too long starts anew.
    mutating func age(by step: Float) {
        switch phase {
        case .ready:
            break
        case let .swinging(seconds):
            phase = seconds + step > Self.longestSeconds ? .ready : .swinging(
                seconds: seconds + step
            )
        case let .drawing(seconds, isDrawn):
            phase = !isDrawn && seconds + step > Self.longestSeconds ? .ready : .drawing(
                seconds: seconds + step, isDrawn: isDrawn
            )
        case let .loosing(seconds):
            phase = seconds + step > Self.longestSeconds ? .ready : .loosing(
                seconds: seconds + step
            )
        }
    }

    /// Whether another living actor stands in the way of the attack. `others` holds each
    /// one's distance and its angle from the aim.
    static func isBlocked(
        targetDistance: Float, others: [(distance: Float, angle: Float)]
    ) -> Bool {
        others.contains { other in
            other.distance < targetDistance && other.angle <= blockCone
                || other.distance <= nearBlockDistance && other.angle <= nearBlockCone
        }
    }
}

extension CombatLoopRuntime {
    /// Asks for one attack. The package calls it on each update until the attack counts.
    public func useWeapon(_ use: WeaponUse, by actor: ReferenceKey) -> WeaponUseProgress {
        var attack = scriptedAttacks[actor] ?? ScriptedAttack(use: use)
        attack.use = use
        let counted = attack.isCounted
        attack.isCounted = false
        attack.isAsked = !counted
        scriptedAttacks[actor] = attack
        return counted ? .counted : .goesOn
    }

    /// The package is done with the weapon. An attack that still runs stops.
    public func endWeaponUse(by actor: ReferenceKey) {
        world?.endPackageShots(by: actor)
        guard
            let attack = scriptedAttacks.removeValue(forKey: actor),
            activity(of: actor) == .notFighting else { return }
        swings.pickedAttacks[actor] = nil
        if attack.phase != .ready {
            world?.raiseCombatEvent(CombatGraphNames.attackStop, on: actor)
        }
    }

    /// The options of the attack `actor` makes for its package; none in a fight, where the
    /// normal rules hold.
    func scriptedOptions(of actor: ReferenceKey) -> WeaponUseOptions? {
        activity(of: actor) == .notFighting ? scriptedAttacks[actor]?.use.options : nil
    }

    struct ScriptedAttackSteps {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
    }
}

extension CombatLoopRuntime.ScriptedAttackSteps {
    func step() {
        for key in owner.scriptedAttacks.keys.sorted() {
            guard
                owner.activity(of: key) == .notFighting,
                owner.drawState(of: key) == .drawn,
                let actor = world.combatActor(key: key), !actor.isDead
            else { continue }
            dropRefusedAttack(of: key)
            owner.scriptedAttacks[key]?.age(by: CombatLoopRuntime.fixedStepSeconds)
            guard let attack = owner.scriptedAttacks[key], attack.isAsked else { continue }
            advance(attack, of: actor)
        }
    }

    /// An animation that still takes out the weapon has no use for the event, so the actor
    /// asks again.
    private func dropRefusedAttack(of key: ReferenceKey) {
        guard
            let attack = owner.scriptedAttacks[key], attack.phase != .ready,
            let sent = attack.sentEvent, world.combatGraphTook(sent, on: key) == false
        else { return }
        owner.scriptedAttacks[key]?.phase = .ready
    }

    private func advance(_ attack: ScriptedAttack, of actor: CombatActorObservation) {
        let weapon = world.combatWeapon(of: actor.key)
        switch attack.phase {
        case .ready:
            world.turnCombatActor(actor, toward: attack.use.aim, as: .aimedWeapon)
            if weapon.handType.isRanged {
                startShot(attack.use, of: actor, bow: weapon)
            } else {
                startSwing(attack.use, of: actor, with: weapon)
            }
        case let .drawing(seconds, isDrawn):
            world.turnCombatActor(actor, toward: attack.use.aim, as: .aimedWeapon)
            guard
                isDrawn, seconds >= ScriptedAttack.drawSeconds,
                !attack.use.options.contains(.aimsOnly),
                isAimed(attack.use, by: actor, within: ScriptedAttack.bowTolerance)
            else { return }
            begin(.loosing(seconds: 0), with: ArcheryGraphNames.attackRelease, by: actor.key)
        case .swinging, .loosing:
            break
        }
    }

    /// The phase is set first, because the animation may fire its events at once. An event
    /// the animation refuses leaves the phase as it was.
    @discardableResult
    private func begin(
        _ phase: ScriptedAttack.Phase, with event: String, by key: ReferenceKey
    ) -> Bool {
        let before = owner.scriptedAttacks[key]
        owner.scriptedAttacks[key]?.phase = phase
        owner.scriptedAttacks[key]?.sentEvent = event
        if case .swinging = phase {
            owner.scriptedAttacks[key]?.landsHits = true
        }
        guard !world.raiseCombatEvent(event, on: key) else { return true }
        owner.scriptedAttacks[key] = before
        return false
    }

    /// Without an arrow the actor waits. The bow is drawn also when it may not fire.
    private func startShot(
        _ use: WeaponUse, of actor: CombatActorObservation, bow: MeleeWeaponProfile
    ) {
        guard world.combatAimPoint(of: actor, at: use.aim, velocity: .zero) != nil else { return }
        begin(
            .drawing(seconds: 0, isDrawn: false),
            with: bow.handType == .crossbow
                ? ArcheryGraphNames.crossbowAttackStart : ArcheryGraphNames.bowAttackStart,
            by: actor.key
        )
    }

    /// A staff swings too, where the animation of the body takes the swing. A human body
    /// refuses it, so the actor only aims. A staff casts nothing here.
    private func startSwing(
        _ use: WeaponUse, of actor: CombatActorObservation, with weapon: MeleeWeaponProfile
    ) {
        let tolerance = weapon.handType == .staff
            ? ScriptedAttack.bowTolerance : ScriptedAttack.meleeTolerance
        guard
            !use.options.contains(.aimsOnly),
            isAimed(use, by: actor, within: tolerance),
            let pick = pick(for: use, by: actor)
        else { return }
        owner.swings.pickedAttacks[actor.key] = pick
        begin(.swinging(seconds: 0), with: pick.event, by: actor.key)
    }

    private func pick(for use: WeaponUse, by actor: CombatActorObservation) -> NPCAttack? {
        var situation = NPCAttackSituation()
        situation.pool = use.options.contains(.powerAttacksOnly) ? .powerOnly : .general
        situation.stamina = world.combatStamina(of: actor.key) ?? 1
        situation.holdsTwoWeapons = world.combatLeftWeapon(of: actor.key) != nil
        let list = CombatLoopRuntime.BehaviorInputReads(owner: owner)
            .clipped(world.combatAttacks(of: actor.key), of: actor.key, world: world)
        if
            situation.pool == .powerOnly,
            NPCAttackPick.candidates(list, situation: situation).isEmpty
        {
            return idlePowerAttack(of: actor.key, stamina: situation.stamina)
        }
        let direction = owner.facing(from: actor.feet, toward: use.aim, fallback: actor.yaw)
        return NPCAttackPick.choose(
            list, situation: situation, aim: (actor.yaw, direction), roll: { owner.unitRoll() }
        )
    }

    /// The power attack the idle tree gives an actor with none to pick, whatever its chance
    /// and its angle. An event outside the race's list starts nothing
    /// (docs/skyrim/ai/use-weapon-procedure.md#only-power-attacks).
    private func idlePowerAttack(of key: ReferenceKey, stamina: Float) -> NPCAttack? {
        guard
            stamina > 0,
            let event = world.combatActionEvent(KillMoveAttempt.powerAttackAction, of: key),
            let entry = world.combatAttacks(of: key).first(where: {
                $0.event?.lowercased() == event.lowercased()
            }),
            let data = entry.properties
        else { return nil }
        return NPCAttack(event: event, data: data)
    }

    /// The actor faces the target, and nobody stands in the way when that counts.
    private func isAimed(
        _ use: WeaponUse, by actor: CombatActorObservation, within tolerance: Float
    ) -> Bool {
        let strikes = CombatLoopRuntime.BehaviorStrikes(owner: owner)
        guard abs(strikes.facingError(of: actor, toward: use.aim)) <= tolerance
        else { return false }
        guard use.options.contains(.holdsWhenBlocked) else { return true }
        let player = world.combatPlayer
        let feet = world.combatActors()
            .filter { !$0.isDead && $0.key != actor.key && $0.key != player.key }
            .map { ($0.key, $0.feet) } + [(player.key, player.feet)]
        let others = feet.filter { $0.0 != use.target }.map { _, point in
            (
                distance: simd_distance(actor.feet, point),
                angle: abs(strikes.facingError(of: actor, toward: point))
            )
        }
        return !ScriptedAttack.isBlocked(
            targetDistance: simd_distance(actor.feet, use.aim), others: others
        )
    }

    // MARK: - The animation's events

    func hear(_ event: String, from key: ReferenceKey) {
        guard
            var attack = owner.scriptedAttacks[key], owner.activity(of: key) == .notFighting
        else { return }
        if let frame = HitFrameEvent(event) {
            guard attack.landsHits else { return }
            if case .swinging = attack.phase {
                attack.count()
                owner.scriptedAttacks[key] = attack
            }
            strike(attack.use, at: frame, from: key)
            return
        }
        if event == CombatGraphNames.attackStop {
            attack.landsHits = false
            owner.scriptedAttacks[key]?.landsHits = false
        }
        switch (event, attack.phase) {
        case (ArcheryGraphNames.bowDrawn, let .drawing(seconds, _)):
            attack.phase = .drawing(seconds: seconds, isDrawn: true)
        case (ArcheryGraphNames.arrowRelease, .loosing):
            attack.count()
            owner.scriptedAttacks[key] = attack
            shoot(attack.use, from: key)
            return
        case (CombatGraphNames.attackStop, .swinging):
            // The swing passed its follow-through without a hit.
            attack.count()
        default:
            return
        }
        owner.scriptedAttacks[key] = attack
    }

    private func strike(_ use: WeaponUse, at frame: HitFrameEvent, from key: ReferenceKey) {
        guard let actor = world.combatActor(key: key) else { return }
        let strikes = CombatLoopRuntime.BehaviorStrikes(owner: owner)
        strikes.payHitFrame(of: key, world: world)
        let strike = strikes.strike(of: frame, by: key, world: world)
        owner.swings.landingHand = strike.hand
        guard let target = strikes.meleeTarget(use.target, world: world) else {
            CombatLoopRuntime.BehaviorStrikes.ObjectStrikes(strikes: strikes)
                .strike(actor: actor, weapon: strike.weapon, world: world)
            return
        }
        if use.options.contains(.alwaysHits) {
            strikes.apply(from: actor, weapon: strike.weapon, to: target.key, world: world)
        } else {
            strikes.resolveContact(
                actor: actor, weapon: strike.weapon, target: target, world: world
            )
        }
    }

    private func shoot(_ use: WeaponUse, from key: ReferenceKey) {
        guard let actor = world.combatActor(key: key) else { return }
        let target = CombatLoopRuntime.BehaviorStrikes(owner: owner)
            .meleeTarget(use.target, world: world)
        var shot = CombatArrowShot(
            shooter: actor, target: target ?? MeleeTarget(key: use.target, feet: use.aim),
            bow: world.combatWeapon(of: key)
        )
        shot.isInFight = false
        shot.options = use.options
        shot.aim = target == nil ? use.aim : nil
        world.fireCombatArrow(shot)
    }
}

extension ProjectileRuntime {
    /// An arrow that lands after its package ended counts as a normal attack.
    func endPackageShots(by shooter: ReferenceKey) {
        for index in live.indices where live[index].shooter == shooter {
            live[index].payload = live[index].payload.afterPackage
        }
    }
}
