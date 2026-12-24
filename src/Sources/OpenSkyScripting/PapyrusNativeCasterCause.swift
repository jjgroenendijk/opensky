// `InterruptCast`, `SetActorCause`, `UsingGamepad`, and `ShakeController`
// (docs/skyrim/scripting/papyrus-world-reads.md#casters-causes-controllers-and-gamebryo-sequences).

import Foundation
public import OpenSkyFormatsESM
import OpenSkyScriptingInterface

/// The cause `SetActorCause` stores on a reference: the actor, where it stood, and a
/// running number. A trap hit reads it as the attacker; no native reads it back.
nonisolated public struct PapyrusActorCause: Equatable, Sendable {
    public let actor: ReferenceKey
    public let position: SIMD3<Float>
    public let serial: UInt32

    public init(actor: ReferenceKey, position: SIMD3<Float>, serial: UInt32) {
        self.actor = actor
        self.position = position
        self.serial = serial
    }
}

extension PapyrusNativeFunctions.CasterCauseNatives {
    static func install(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference", functionName: "InterruptCast"
        ) { call, context in
            guard
                let world = context.world,
                let receiver = call.receiver, let key = world.referenceKey(for: receiver)
            else { return failure(call, "InterruptCast needs a world runtime and a receiver") }
            world.roles.magic.interruptCasts(by: key)
            return .returned(.none)
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference", functionName: "SetActorCause"
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge,
                let receiver = call.receiver, let key = world.referenceKey(for: receiver)
            else { return failure(call, "SetActorCause needs a world runtime and a receiver") }
            world.causeTracking.setActorCause(
                objectArgument(call, at: 0).flatMap(world.referenceKey(for:)),
                on: key
            )
            return .returned(.none)
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Game", functionName: "UsingGamepad"
        ) { _, context in
            let controller = (context.world as? PapyrusWorldStateBridge)?.ports.controller
            return .returned(.boolean(controller?.usingGamepad ?? false))
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Game", functionName: "ShakeController"
        ) { call, context in
            (context.world as? PapyrusWorldStateBridge)?.ports.controller?.shakeController(
                small: float(call, at: 0) ?? 0, big: float(call, at: 1) ?? 0,
                duration: float(call, at: 2) ?? 0
            )
            return .returned(.none)
        })
    }
}

extension PapyrusWorldStateBridge {
    /// The actor `SetActorCause` stored on a reference. The explosion of its
    /// projectile copies it.
    public func actorCause(of key: ReferenceKey) -> ReferenceKey? {
        runState.actorCauses[key]?.actor
    }

    public func setActorCause(_ actor: ReferenceKey?, on key: ReferenceKey) {
        causeTracking.setActorCause(actor, on: key)
    }

    /// Who caused what happens to a reference, and where that actor stood.
    struct CauseTracking {
        let bridge: PapyrusWorldStateBridge
    }

    var causeTracking: CauseTracking {
        CauseTracking(bridge: self)
    }
}

extension PapyrusWorldStateBridge.CauseTracking {
    /// Stores the cause with the actor's position now; nil clears it.
    func setActorCause(_ actor: ReferenceKey?, on key: ReferenceKey) {
        guard let actor else {
            bridge.runState.actorCauses[key] = nil
            return
        }
        bridge.runState.lastActorCauseSerial &+= 1
        bridge.runState.actorCauses[key] = PapyrusActorCause(
            actor: actor,
            position: livePosition(of: actor) ?? .zero,
            serial: bridge.runState.lastActorCauseSerial
        )
    }
}
