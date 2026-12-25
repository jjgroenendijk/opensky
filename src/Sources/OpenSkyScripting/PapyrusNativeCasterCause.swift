// `InterruptCast`, `SetActorCause`, `UsingGamepad`, and `ShakeController`
// (docs/skyrim/scripting/papyrus-world-reads.md#casters-causes-controllers-and-gamebryo-sequences).

import Foundation
public import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.CasterCauseNatives {
    static func install(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference", functionName: "InterruptCast"
        ) { call, context in
            guard
                let world = context.world,
                let receiver = call.receiver, let key = world.referenceKey(for: receiver)
            else { return noObject(call, "InterruptCast needs a world runtime and a receiver") }
            world.roles.magic.interruptCasts(by: key)
            return .returned(.none)
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference", functionName: "SetActorCause"
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge,
                let receiver = call.receiver, let key = world.referenceKey(for: receiver)
            else { return noObject(call, "SetActorCause needs a world runtime and a receiver") }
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
        worldState.component(ReferenceActorCause.self, for: key)?.actor
            ?? runState.passingCauses[key]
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
        guard bridge.referenceState(for: key) != nil else {
            bridge.runState.passingCauses[key] = actor
            return
        }
        guard let actor else {
            bridge.worldState.reset(.actorCause, for: key)
            return
        }
        bridge.write(
            ReferenceActorCause(actor: actor, position: livePosition(of: actor) ?? .zero).erased,
            for: key
        )
    }
}
