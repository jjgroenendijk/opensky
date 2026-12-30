// Object animation natives. With an object behaviour graph, `PlayAnimation`
// raises a graph event and the waits end when the graph fires the named event.
// Without one they answer at once with a deviation, so latent chains run on.
// See docs/skyrim/animation/object-animation.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldInterface

extension PapyrusNativeFunctions.AnimationNatives {
    /// The wait without a graph: a trap loops on it while its cell is loaded, and an
    /// instant answer would spin that loop.
    static let animationEventWaitSeconds = 1.0

    public static func installDeferredAnimation(into registry: inout PapyrusNativeRegistry) {
        // `bool Function PlayAnimation(string asAnimation) native`
        animationNative("PlayAnimation", into: &registry) { call, bridge, key in
            guard let event = string(call, at: 0), bridge.playAnimation(event, on: key) else {
                return nil
            }
            return .returned(.boolean(true))
        }
        // `bool Function PlayAnimationAndWait(string asAnimation, string asEventName) native`
        animationNative("PlayAnimationAndWait", into: &registry) { call, bridge, key in
            guard
                let event = string(call, at: 0),
                let awaited = string(call, at: 1),
                bridge.playAnimation(event, on: key),
                let token = bridge.awaitAnimationEvent(awaited, on: key)
            else { return nil }
            return .suspended(.external(token))
        }
        // `bool Function WaitForAnimationEvent(string asEventName) native`
        animationNative("WaitForAnimationEvent", into: &registry) { call, bridge, key in
            guard
                let awaited = string(call, at: 0),
                let token = bridge.awaitAnimationEvent(awaited, on: key)
            else { return nil }
            return .suspended(.external(token))
        }
        // `Debug.SendAnimationEvent(ObjectReference arRef, string asEventName)` raises the
        // event like `PlayAnimation` does.
        registry.register(PapyrusNativeFunction(
            scriptName: "Debug", functionName: "SendAnimationEvent"
        ) { call, context in
            if
                let world = context.world as? PapyrusWorldStateBridge,
                let bridge = world.ports.objectAnimation,
                let key = objectArgument(call, at: 0).flatMap(world.referenceKey(for:)),
                let event = string(call, at: 1), bridge.playAnimation(event, on: key)
            {
                return .returned(.none)
            }
            context.log.append("Deferred animation \(call.qualifiedName)")
            return .deviated(.none, .deferredAnimation)
        })
        PapyrusNativeFunctions.AnimationVariablesNatives.installAnimationVariables(into: &registry)
        PapyrusNativeFunctions.SubGraphsNatives.installSubGraphNatives(into: &registry)
        installGamebryoAnimation(into: &registry)
    }

    /// `PlayGamebryoAnimation(asAnimation, abStartOver, afEaseInTime)` plays a named sequence
    /// of the reference's own mesh, not a behaviour graph.
    private static func installGamebryoAnimation(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference",
            functionName: "PlayGamebryoAnimation"
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge,
                let bridge = world.ports.objectAnimation,
                let receiver = call.receiver, let key = world.referenceKey(for: receiver)
            else {
                context.log.append("Deferred animation \(call.qualifiedName)")
                return .deviated(.boolean(false), .deferredAnimation)
            }
            let name = string(call, at: 0) ?? ""
            let play = bridge.playGamebryoAnimation(
                name, on: key, startOver: boolean(call, at: 1, default: false),
                easeIn: float(call, at: 2) ?? 0
            )
            switch play {
            case .played:
                return .returned(.boolean(true))
            case .noModel:
                return objectError(call, "has no 3d and cannot have an animation played on it")
            case .noController:
                return objectError(
                    call,
                    "has no animation controller manager and cannot have an "
                        + "animation played on it"
                )
            case .noSequence:
                return objectError(call, "does not have an animation named \"\(name)\"")
            }
        })
    }

    /// Registers a native that runs `body` when the receiver has a graph. A nil
    /// answer falls back: `WaitForAnimationEvent` is paced, the rest answer at once.
    private static func animationNative(
        _ functionName: String,
        into registry: inout PapyrusNativeRegistry,
        body: @escaping @MainActor (
            PapyrusNativeCall, any PapyrusObjectAnimationBridge, ReferenceKey
        ) -> PapyrusNativeResult?
    ) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference",
            functionName: functionName
        ) { call, context in
            if
                let world = context.world as? PapyrusWorldStateBridge,
                let bridge = world.ports.objectAnimation,
                let receiver = call.receiver, let key = world.referenceKey(for: receiver),
                let result = body(call, bridge, key)
            {
                return result
            }
            if functionName == "WaitForAnimationEvent" {
                context.log.append("Paced \(call.qualifiedName)")
                return .suspended(.realSecondsAnswering(animationEventWaitSeconds, .boolean(true)))
            }
            context.log.append("Deferred animation \(call.qualifiedName)")
            return .deviated(.boolean(true), .deferredAnimation)
        })
    }
}
