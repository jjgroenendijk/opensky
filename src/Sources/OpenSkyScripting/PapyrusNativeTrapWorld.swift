// Trap natives that change the world: `PlaceAtMe`, `ApplyHavokImpulse`,
// `PushActorAway`, and the pushback and stagger of `ProcessTrapHit`. The app answers
// through `PapyrusTrapWorldBridge`. See docs/skyrim/physics/traps.md.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldState
import simd

/// The receiver of a trap-world native and the worlds it reaches.
@MainActor
struct TrapWorldTarget {
    let world: PapyrusWorldStateBridge
    let trapWorld: any PapyrusTrapWorldBridge
    let key: ReferenceKey
}

extension PapyrusNativeFunctions.TrapWorldNatives {
    static func installTrapWorld(into registry: inout PapyrusNativeRegistry) {
        installPlaceAtMe(into: &registry)
        installPlaceActorAtMe(into: &registry)
        // The CK wiki: the vector is normalized first, and a zero-length one fails.
        trapWorldReference("ApplyHavokImpulse", into: &registry) { call, target in
            guard
                let direction = vector(call, from: 0), simd_length(direction) > 0,
                let magnitude = float(call, at: 3), magnitude.isFinite
            else {
                return failure(call, "ApplyHavokImpulse needs a direction and a magnitude")
            }
            _ = target.trapWorld.applyImpulse(simd_normalize(direction) * magnitude, to: target.key)
            return .returned(.none)
        }
        trapWorldReference("PushActorAway", into: &registry) { call, target in
            guard
                let handle = objectArgument(call, at: 0),
                let actor = target.world.referenceKey(for: handle),
                let force = float(call, at: 1), force.isFinite
            else { return failure(call, "PushActorAway needs an actor and a force") }
            // A negative force pulls the actor in (CK wiki "PushActorAway").
            _ = target.trapWorld.knockDownActor(actor, awayFrom: target.key, magnitude: force)
            return .returned(.none)
        }
    }

    /// `ObjectReference PlaceAtMe(Form akFormToPlace, int aiCount = 1, ...)`. A base
    /// the app cannot place answers None, as the game does for a failed placement.
    private static func installPlaceAtMe(into registry: inout PapyrusNativeRegistry) {
        trapWorldReference("PlaceAtMe", into: &registry) { call, target in
            guard
                let handle = objectArgument(call, at: 0),
                let base = target.world.referenceKey(for: handle)
            else { return failure(call, "PlaceAtMe needs a form to place") }
            let count = max(1, Int(integer(call, at: 1) ?? 1))
            guard
                let placed = target.trapWorld.placeAtMe(base, at: target.key, count: count),
                let result = target.world.objectHandle(for: placed)
            else { return .returned(.none) }
            return .returned(.object(result))
        }
    }

    /// `Actor PlaceActorAtMe(ActorBase akActorToPlace, int aiLevelMod = 4, EncounterZone
    /// akZone = None)`. The level modifier is the difficulty of the actor's roll
    /// (docs/skyrim/items/leveled-lists.md). The zone is not read.
    private static func installPlaceActorAtMe(into registry: inout PapyrusNativeRegistry) {
        scriptState("ObjectReference", "PlaceActorAtMe", into: &registry) { call, bridge, key in
            guard
                let handle = objectArgument(call, at: 0),
                let base = bridge.referenceKey(for: handle)
            else {
                return failure(call, "PlaceActorAtMe needs an actor base")
            }
            guard
                let placed = bridge.spawnReference(of: base, at: key),
                let result = bridge.objectHandle(for: placed)
            else { return .returned(.none) }
            if var spawn = bridge.worldState.component(ReferenceSpawnState.self, for: placed) {
                spawn.levelModifier = integer(call, at: 1)
                bridge.worldState.set(spawn, for: placed, in: spawn.location)
            }
            return .returned(.object(result))
        }
    }

    /// The pushback and stagger of `ProcessTrapHit(akTrap, afDamage, afPushback, afXVel,
    /// afYVel, afZVel, afXPos, afYPos, afZPos, aeMaterial, afStagger)`: the trap's
    /// velocity gives the direction.
    static func pushBack(
        _ call: PapyrusNativeCall, world: any PapyrusWorldBridge, actor: ReferenceKey
    ) {
        guard let trapWorld = (world as? PapyrusWorldStateBridge)?.ports.trapWorld else { return }
        if let stagger = float(call, at: 10), stagger.isFinite, stagger > 0 {
            _ = trapWorld.staggerActor(actor, magnitude: min(stagger, 1))
        }
        guard
            let pushback = float(call, at: 2), pushback.isFinite,
            pushback > 0,
            let handle = objectArgument(call, at: 0),
            let trap = world.referenceKey(for: handle)
        else { return }
        let velocity = vector(call, from: 3)
        let direction = velocity.flatMap { simd_length($0) > 0 ? simd_normalize($0) : nil }
        _ = trapWorld.pushActor(actor, awayFrom: trap, along: direction, speed: pushback)
    }

    /// A trap hit names no attacker of its own, so the cause stored on the trap
    /// (`akTrap`) by `SetActorCause` counts as the attacker
    /// (docs/skyrim/scripting/papyrus-world-reads.md#setactorcause). The blame comes before the
    /// damage, because a deadly hit still records the assault. The death itself has no killer.
    static func blameCause(
        _ call: PapyrusNativeCall, world: any PapyrusWorldBridge, actor: ReferenceKey,
        damage: Float
    ) {
        guard
            let bridge = world as? PapyrusWorldStateBridge,
            let trapWorld = bridge.ports.trapWorld
        else { return }
        if
            let handle = objectArgument(call, at: 0),
            let trap = world.referenceKey(for: handle),
            let cause = bridge.actorCause(of: trap), cause != actor
        {
            trapWorld.noteTrapHit(on: actor, by: cause, damage: damage)
        }
        trapWorld.noteStrikeWithoutKiller(on: actor)
    }

    static func vector(_ call: PapyrusNativeCall, from index: Int) -> SIMD3<Float>? {
        guard
            let x = float(call, at: index),
            let y = float(call, at: index + 1),
            let z = float(call, at: index + 2)
        else { return nil }
        let value = SIMD3(x, y, z)
        return value.x.isFinite && value.y.isFinite && value.z.isFinite ? value : nil
    }

    /// Registers an `ObjectReference` native that needs the trap world. Without it
    /// the native stays a traced stub, so the script runs on.
    static func trapWorldReference(
        _ functionName: String,
        into registry: inout PapyrusNativeRegistry,
        body: @escaping @MainActor (PapyrusNativeCall, TrapWorldTarget) -> PapyrusNativeResult
    ) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference",
            functionName: functionName
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge,
                let receiver = call.receiver, let key = world.referenceKey(for: receiver)
            else { return needsWorld(call) }
            guard let trapWorld = world.ports.trapWorld else {
                context.log.append("Stubbed \(call.qualifiedName)")
                return .deviated(.none, .stubbed)
            }
            return body(call, TrapWorldTarget(world: world, trapWorld: trapWorld, key: key))
        })
    }
}
