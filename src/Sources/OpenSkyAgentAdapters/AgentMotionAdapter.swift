import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import simd

/// What `AgentMotionAdapter` reads from the session.
@MainActor
public protocol AgentMotionHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var combatWorld: any CombatWorldPort { get }
    var dragonFlight: any DragonFlightPort { get }
    var dragonFlightWorld: any DragonFlightWorldPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var mountWorld: any MountWorldPort { get }
    var mounts: any MountPort { get }
    var ragdoll: any RagdollPort { get }
    var renderer: (any RendererPort)? { get }
}

/// Part of `AgentWorldAdapter`, over its own narrow host.
struct AgentMotionAdapter {
    let hub: AgentHub
    let game: any AgentMotionHost
}

extension AgentMotionAdapter {
    func setCameraMode(_ name: String) throws(AgentFailure) -> AgentJSON {
        guard let gameSession = game.gameSession else { throw hub.notReady() }
        let mode: CameraMovementMode = switch name.lowercased() {
        case "fly": .fly
        case "first": .walk
        case "third": .thirdPerson
        default: throw AgentFailure(.invalidArgument, "mode must be fly, first, or third")
        }
        gameSession.setMovementMode(mode)
        return ["movementMode": .string(String(describing: gameSession.movementMode))]
    }

    /// The game's seat offset turns the view left, so a turn to the right is negative.
    func setSeatedLook(yawDegrees: Float, cartView: Bool?) throws(AgentFailure) -> AgentJSON {
        guard let gameSession = game.gameSession else { throw hub.notReady() }
        guard gameSession.playerSeat != nil else {
            throw AgentFailure(.invalidArgument, "the player is not seated")
        }
        gameSession.motion.seatedYawOffset = -MatrixMath.radians(fromDegrees: yawDegrees)
        if let cartView {
            gameSession.motion.isCartView = cartView
        }
        return Self.seatedLookState(of: gameSession.motion)
    }

    /// The view controls `state player` shows: the Toggle POV key, the zoom, and the look limits.
    static func viewState(of motion: any SessionMotionPort) -> [String: AgentJSON] {
        [
            "pointOfView": [
                "keyHeld": .bool(motion.isPointOfViewHeld),
                "zoom": .init(motion.thirdPersonZoom),
                "targetZoom": .init(motion.thirdPersonTargetZoom),
                "offset": .init(motion.thirdPersonViewOffset),
                "targetOffset": .init(motion.thirdPersonTargetOffset),
                "freeTurn": [
                    "yawDegrees": .init(-MatrixMath.degrees(fromRadians: motion.freeTurn.yaw)),
                    "pitchDegrees": .init(MatrixMath.degrees(fromRadians: motion.freeTurn.pitch))
                ]
            ],
            "seatedLook": seatedLookState(of: motion),
            "riderLookLimits": motion.riderLookPitchRange.map { range in
                [
                    "downDegrees": .init(-MatrixMath.degrees(fromRadians: range.lowerBound)),
                    "upDegrees": .init(MatrixMath.degrees(fromRadians: range.upperBound))
                ]
            } ?? .null
        ]
    }

    /// The seated look the first-person view shows: yaw positive to the right, in degrees.
    static func seatedLookState(of motion: any SessionMotionPort) -> AgentJSON {
        [
            "yawDegrees": .init(-MatrixMath.degrees(fromRadians: motion.seatedYawOffset)),
            "lookPitchDegrees": .init(MatrixMath.degrees(fromRadians: motion.seatedLookPitch)),
            "yawLimitDegrees": motion.seatedYawLimit
                .map { .init(MatrixMath.degrees(fromRadians: $0)) } ?? .null,
            "cartView": .bool(motion.isCartView),
            "pitchBlending": .bool(motion.isSeatedPitchBlending)
        ]
    }

    func orderFlight(
        _ reference: String, order: AgentFlightOrder, target: String?
    ) throws(AgentFailure) -> AgentJSON {
        let actor = try hub.resolveReference(reference)
        guard game.combatWorld.actorFlies(actor.key) else {
            throw AgentFailure(.invalidArgument, "\(reference) does not fly")
        }
        let flightOrder: DragonFlightOrder? = switch order {
        case .takeOff: .takeOff
        case .land: .land
        case .perch: .perch
        case .hasty: .hastyLand
        case .crash: .crashLand
        case .grab: nil
        }
        guard let flightOrder else {
            return try orderGrab(actor, target: target ?? "")
        }
        if game.mounts.drive?.mount == actor.key {
            game.mountWorld.run(game.mounts.orderDragon(flightOrder))
        } else {
            game.dragonFlight.order(flightOrder, for: actor.key)
        }
        return ["ref": .formID(actor.formID.rawValue), "order": .string(order.rawValue)]
    }

    private func orderGrab(
        _ actor: AgentReference, target: String
    ) throws(AgentFailure) -> AgentJSON {
        guard game.mounts.drive?.mount != actor.key else {
            throw AgentFailure(.invalidArgument, "the player rides this dragon")
        }
        let caught = try hub.resolveReference(target)
        game.dragonFlight.orderGrab(of: caught.key, for: actor.key)
        return [
            "ref": .formID(actor.formID.rawValue), "order": .string("grab"),
            "target": .formID(caught.formID.rawValue)
        ]
    }

    func flightState(reference: String?) throws(AgentFailure) -> AgentJSON {
        if let reference {
            let actor = try hub.resolveReference(reference)
            var json = flightJSON(of: actor.key)
            json["ref"] = .formID(actor.formID.rawValue)
            return .object(json)
        }
        let flying = game.dragonFlightWorld.flyingStates.keys.sorted()
        return [
            "flying": .array(flying.map { key in
                var json = flightJSON(of: key)
                json["ref"] = behaviour.formID(of: key) ?? .string("\(key)")
                return .object(json)
            }),
            "eventsHandled": .init(game.dragonFlight.handledEvents)
        ]
    }

    /// With a reference, whether the player can mount that actor, and why not.
    func mountState(reference: String?) throws(AgentFailure) -> AgentJSON {
        guard let reference else { return mountState() }
        let actor = try hub.resolveReference(reference)
        let refusal = game.mountWorld.mountRefusal(of: actor.key)
        return [
            "ref": .formID(actor.formID.rawValue),
            "mountable": .bool(refusal == nil),
            "refusal": refusal.map { .string($0.rawValue) } ?? .null
        ]
    }

    private func mountState() -> AgentJSON {
        let mounts = game.mounts
        guard let drive = mounts.drive else {
            return [
                "riding": .bool(false),
                "lastMount": mounts.lastMount.flatMap(behaviour.formID) ?? .null
            ]
        }
        let orders = mounts.dragonOrders
        return [
            "riding": .bool(true),
            "ref": behaviour.formID(of: drive.mount) ?? .string("\(drive.mount)"),
            "kind": .string("\(drive.kind)"),
            "phase": .string("\(mounts.phase)"),
            "speed": .init(drive.motion.speed),
            "heading": .init(drive.heading),
            "turnRateDegrees": .init(MatrixMath.degrees(fromRadians: drive.turn.rate)),
            "sprintAllowed": .bool(drive.bridge.isSprintAllowed),
            "stamina": mountStamina(drive.mount),
            "flight": drive.flight.map { .object(Self.flightJSON($0)) } ?? .null,
            "orders": drive.kind == .dragon ? [
                "landingRequested": .bool(orders.landingRequested),
                "landTimer": .init(orders.landTimer),
                "waitingOrder": orders.waitingOrder.map { .string("\($0)") } ?? .null,
                "flightMark": .bool(orders.isFlightMarked),
                "travelPoint": .init(orders.travelPoint),
                "orbitMarker": orders.orbitMarker.map(AgentJSON.init) ?? .null,
                "lockedTarget": orders.lockedTarget.flatMap(behaviour.formID) ?? .null,
                "lockCandidates": .array(orders.lockCandidates.map {
                    behaviour.formID(of: $0) ?? .string("\($0)")
                }),
                "lockIsToggle": .bool(mounts.lockIsToggle),
                "switchedTarget": orders.switchedTarget.flatMap(behaviour.formID) ?? .null,
                "attacking": .bool(orders.isAttacking),
                "breath": .string("\(orders.breath)"),
                "breathCooldown": .init(orders.breathCooldown)
            ] : .null
        ]
    }

    private func mountStamina(_ key: ReferenceKey) -> AgentJSON {
        guard
            let runtime = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return .null }
        return [
            "current": .init(runtime.current(of: holder).stamina),
            "maximum": .init(runtime.maximums(of: holder).stamina)
        ]
    }

    private func flightJSON(of key: ReferenceKey) -> [String: AgentJSON] {
        if let drive = game.mounts.drive, drive.mount == key, let flight = drive.flight {
            let orders = game.mounts.dragonOrders
            var json = Self.flightJSON(flight)
            json["ridden"] = .bool(true)
            json["rider"] = [
                "lockedTarget": orders.lockedTarget.flatMap(behaviour.formID) ?? .null,
                "switchedTarget": orders.switchedTarget.flatMap(behaviour.formID) ?? .null,
                "attacking": .bool(orders.isAttacking)
            ]
            return json
        }
        var json = game.dragonFlight.flights[key].map(Self.flightJSON)
            ?? ["phase": .string("grounded"), "state": .init(0)]
        json["order"] = game.dragonFlight.orders[key].map { .string($0.rawValue) } ?? .null
        json["landingEvent"] = game.dragonFlight.landingEvents[key].map(AgentJSON.string) ?? .null
        json["grabs"] = game.dragonFlight.grabTargets[key].flatMap(behaviour.formID) ?? .null
        if let perch = game.dragonFlight.flights[key]?.perch {
            json["perch"] = behaviour
                .formID(of: perch.reference) ?? .string("\(perch.reference)")
        }
        json["getIsFlying"] = .bool(game.dragonFlightWorld.isFlying(key))
        return json
    }

    private static func flightJSON(_ state: any DragonFlightStatePort) -> [String: AgentJSON] {
        [
            "phase": .string("\(state.phase)"),
            "state": .init(Int(state.phase.rawValue)),
            "feet": .init(state.feet),
            "yaw": .init(state.yaw),
            "speed": .init(state.speed),
            "verticalSpeed": .init(state.verticalSpeed),
            "pitch": .init(state.pitch),
            "approaching": .bool(state.isApproaching),
            "landingRequest": .string(state.landingRequest.rawValue),
            "perched": .bool(state.phase == .perched),
            "landingPoint": state.landingPoint.map(AgentJSON.init) ?? .null
        ]
    }

    func impulsesState() -> AgentJSON {
        impulseReadout.impulsesState()
    }

    func knock(_ reference: String, damage: Float) throws(AgentFailure) -> AgentJSON {
        let actor = try hub.resolveReference(reference)
        let knock = game.combat.forceKnockBack(actor.key, damage: damage)
        return [
            "ref": .formID(actor.formID.rawValue),
            "knocked": .bool(knock != nil),
            "speed": knock.map { .init($0.speed) } ?? .null,
            "knockdown": .bool(knock?.isKnockdown ?? false)
        ]
    }

    func knockDebug(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentJSON {
        switch command {
        case let .knock(reference, damage): try knock(reference, damage: damage)
        case let .knockdown(reference, magnitude): try knockDown(reference, magnitude: magnitude)
        case let .seatedLook(yaw, cartView): try setSeatedLook(yawDegrees: yaw, cartView: cartView)
        case let .camera(mode): try setCameraMode(mode)
        default: throw AgentFailure(.invalidArgument, "not a motion command")
        }
    }

    func knockDown(_ reference: String, magnitude: Float) throws(AgentFailure) -> AgentJSON {
        let actor = try hub.resolveReference(reference)
        let source = game.combat.meleeAttacker.feet
        let knocked = game.effectsWorld.knockDown(actor.key, from: source, magnitude: magnitude)
        return [
            "ref": .formID(actor.formID.rawValue),
            "knocked": .bool(knocked),
            "ragdoll": .bool(game.ragdoll.knockdowns.isKnockedDown(actor.key))
        ]
    }
}

extension AgentMotionAdapter {
    private var behaviour: AgentBehaviourAdapter {
        AgentBehaviourAdapter(hub: hub, game: hub.hosts)
    }
}

extension AgentMotionAdapter {
    var impulseReadout: AgentImpulseReadout {
        AgentImpulseReadout(game: game, behaviour: behaviour)
    }
}

struct AgentImpulseReadout {
    let game: any AgentMotionHost
    let behaviour: AgentBehaviourAdapter

    func impulsesState() -> AgentJSON {
        guard let impulses = game.combat.impulses else { return ["available": .bool(false)] }
        let settings = impulses.settings
        return [
            "available": .bool(true),
            "settings": [
                "knockbackDamageMult": .init(settings.knockbackDamageMult),
                "knockbackDamageBase": .init(settings.knockbackDamageBase),
                "knockdownChance": .init(settings.knockdownChance),
                "gameplayImpulseScale": .init(settings.gameplayImpulseScale),
                "explosionMaxImpulse": .init(settings.explosionMaxImpulse),
                "splashTimer": .init(impulses.water.splashTimer),
                "knockbackForceMax": .init(settings.knockbackForceMax),
                "knockbackTime": .init(settings.knockbackTime),
                "knockdownCurrentHealthThreshold": .init(settings.knockdownCurrentHealthThreshold),
                "explosionSourceRefMult": .init(settings.explosionSourceRefMult),
                "projectileKnockBiped": .init(settings.projectileKnock.biped),
                "splashModel": .string(impulses.water.splashModel),
                "waterKnockdownVelocity": .init(impulses.water.knockdownVelocity)
            ],
            "knockdowns": knockdownsJSON(),
            "splashCount": .init(impulses.splashCount),
            "waterRings": .init(game.renderer?.waterRipples.ripples.count ?? 0),
            "playerWater": playerWaterJSON(),
            "events": .array(impulses.events.map(eventJSON))
        ]
    }

    /// The water over the player's feet and what its current added to the last step.
    func playerWaterJSON() -> AgentJSON {
        guard let plan = game.gameSession?.locomotion.status.lastPlan, let water = plan.water
        else { return .null }
        return [
            "surface": .init(water.surface),
            "current": .init(water.current),
            "push": .init(plan.waterPush),
            "dangerous": .bool(water.isDangerous),
            "waterType": water.waterType.map { .formID($0.rawValue) } ?? .null
        ]
    }

    func knockdownsJSON() -> AgentJSON {
        let phases = game.ragdoll.knockdowns.phases
        return .array(phases.keys.sorted().compactMap { key in
            switch phases[key] {
            case let .down(remaining):
                ["ref": reference(key), "phase": "down", "remaining": .init(remaining)]
            case let .gettingUp(elapsed, duration):
                [
                    "ref": reference(key), "phase": "gettingUp", "elapsed": .init(elapsed),
                    "duration": .init(duration)
                ]
            case nil: nil
            }
        })
    }

    func eventJSON(_ event: ImpulseEvent) -> AgentJSON {
        switch event {
        case let .knock(key, speed, knockdown, cause):
            [
                "kind": "knock", "ref": reference(key), "speed": .init(speed),
                "knockdown": .bool(knockdown), "cause": .string(cause.rawValue)
            ]
        case let .push(key, impulse, cause):
            [
                "kind": "push", "ref": reference(key), "impulse": .init(impulse),
                "cause": .string(cause.rawValue)
            ]
        case let .splash(splash):
            [
                "kind": "splash", "ref": splash.source.map(reference) ?? .null,
                "weight": .string(splash.weight.rawValue), "model": .string(splash.model),
                "sound": splash.weight.sound.map(AgentJSON.string) ?? .null,
                "scale": .init(splash.scale), "cause": .string(splash.kind.rawValue),
                "position": .array(
                    [splash.position.x, splash.position.y, splash.position.z]
                        .map { .init($0) }
                )
            ]
        case let .actorSplash(splash):
            [
                "kind": "actorSplash", "ref": reference(splash.source),
                "humanoidVolume": .init(splash.humanoidVolume),
                "weight": .string(splash.weight.rawValue),
                "sound": splash.weight.sound.map(AgentJSON.string) ?? .null,
                "scale": .init(splash.scale), "position": AgentJSON(splash.feet)
            ]
        case let .physicsDamage(body, actor, damage):
            [
                "kind": "physicsDamage", "body": reference(body), "ref": reference(actor),
                "damage": .init(damage)
            ]
        case let .collision(collision):
            [
                "kind": "collision", "ref": reference(collision.body),
                "speedLoss": .init(collision.speedLoss), "gain": .init(collision.gain),
                "material": collision.material.map { .string("\($0)") } ?? .null
            ]
        }
    }

    func reference(_ key: ReferenceKey) -> AgentJSON {
        key == .player ? .string("player") : behaviour.formID(of: key) ?? .string("\(key)")
    }
}
