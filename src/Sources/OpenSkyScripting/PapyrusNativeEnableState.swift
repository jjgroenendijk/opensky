// `Enable`, `Disable`, and the reads of the enable state, with their fades:
// docs/skyrim/scripting/papyrus-activation.md#enable-and-disable.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.ObjectReferenceNatives {
    private struct EnableCall {
        let name: String
        let enables: Bool
        /// Whether the call waits for the fade.
        let waits: Bool
    }

    static func installEnableState(into registry: inout PapyrusNativeRegistry) {
        for change in [
            EnableCall(name: "Enable", enables: true, waits: true),
            EnableCall(name: "EnableNoWait", enables: true, waits: false),
            EnableCall(name: "Disable", enables: false, waits: true),
            EnableCall(name: "DisableNoWait", enables: false, waits: false)
        ] {
            registry.register(PapyrusNativeFunction(
                scriptName: "ObjectReference", functionName: change.name
            ) { call, context in
                guard let target = worldTarget(call, context) else { return needsWorld(call) }
                guard !hasEnableParent(target.key, in: target.world) else {
                    let verb = change.enables ? "enable" : "disable"
                    return failure(
                        call, "cannot \(verb) an object with an enable state parent"
                    )
                }
                return apply(
                    change, to: target.key, in: target.world,
                    fades: boolean(call, at: 0, default: false)
                )
            })
        }
        for (name, enabledAnswer) in [("IsEnabled", true), ("IsDisabled", false)] {
            registry.register(PapyrusNativeFunction(
                scriptName: "ObjectReference", functionName: name
            ) { call, context in
                guard let target = worldTarget(call, context) else { return needsWorld(call) }
                guard let state = target.world.referenceState(for: target.key) else {
                    return needsResidentReference(call)
                }
                return .returned(.boolean(state.enableState.isEnabled == enabledAnswer))
            })
        }
    }

    /// A call for the state the object is already in does nothing. Otherwise the call ends a
    /// fade in the other direction, and fades or changes the object at once.
    private static func apply(
        _ change: EnableCall, to key: ReferenceKey, in world: any PapyrusWorldBridge, fades: Bool
    ) -> PapyrusNativeResult {
        let bridge = world as? PapyrusWorldStateBridge
        let running = bridge?.natives.objectFade.fadesIn?(key)
        let isEnabled = world.referenceState(for: key)?.enableState.isEnabled
        if isEnabled == change.enables, running != !change.enables {
            return .returned(.none)
        }
        if fades, let bridge, bridge.natives.objectFade.start != nil {
            let token = change.waits ? bridge.sounds.nextLatentWaitToken() : nil
            bridge.startFade(of: key, fadesIn: change.enables, call: token)
            return token.map { .suspended(.external($0)) } ?? .returned(.none)
        }
        if running != nil {
            bridge?.cancelFade(of: key)
        }
        world.write(ReferenceEnableState(isEnabled: change.enables).erased, for: key)
        return .returned(.none)
    }

    private static func hasEnableParent(
        _ key: ReferenceKey, in world: any PapyrusWorldBridge
    ) -> Bool {
        let bridge = world as? PapyrusWorldStateBridge
        let entry = bridge?.ports.references.flatMap {
            $0.referenceEntry(key: key) ?? $0.pluginPlacement(of: key)?.entry
        }
        return entry?.placedReference?.enableParent != nil
            || entry?.placedActor?.enableParent != nil
    }
}
