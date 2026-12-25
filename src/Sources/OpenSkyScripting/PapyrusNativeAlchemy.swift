// `Ingredient` and `Potion` natives: which effects the player knows, and whether the
// item is hostile. Creation Kit wiki "Ingredient Script":
// <https://ck.uesp.net/wiki/Ingredient_Script>. See docs/skyrim/items/alchemy.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.AlchemyNatives {
    static func installAlchemy(into registry: inout PapyrusNativeRegistry) {
        for script in ["Ingredient", "Potion"] {
            onItemForm(script, "IsHostile", into: &registry) { call, bridge, item in
                guard let hostile = bridge.isHostileItem(item) else {
                    return noObject(call, "IsHostile needs a potion or an ingredient")
                }
                return .returned(.boolean(hostile))
            }
        }
        onItemForm("Ingredient", "LearnEffect", into: &registry) { call, bridge, item in
            let index = integer(call, at: 0).map { [Int($0)] } ?? []
            return bridge.learnIngredientEffects(item, indices: index)
                ? .returned(.none) : noObject(call, "LearnEffect needs an ingredient")
        }
        onItemForm("Ingredient", "LearnAllEffects", into: &registry) { call, bridge, item in
            bridge.learnIngredientEffects(item, indices: nil)
                ? .returned(.none) : noObject(call, "LearnAllEffects needs an ingredient")
        }
        onItemForm("Ingredient", "LearnNextEffect", into: &registry) { call, bridge, item in
            guard let index = bridge.learnNextIngredientEffect(item) else {
                return noObject(call, "LearnNextEffect needs an ingredient")
            }
            return .returned(.integer(Int32(index)))
        }
    }

    /// A native called on an item form, which resolves to its load-order FormID.
    private static func onItemForm(
        _ script: String, _ name: String,
        into registry: inout PapyrusNativeRegistry,
        body: @escaping @MainActor (PapyrusNativeCall, any PapyrusAlchemyBridge, FormID)
            -> PapyrusNativeResult
    ) {
        let native = PapyrusNativeFunction(
            scriptName: script, functionName: name
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge,
                let bridge = world.ports.alchemy,
                case let .plugin(plugin, objectID)? = call.receiver
                    .flatMap(world.referenceKey(for:)),
                let item = world.formIDResolver?.localFormID(
                    of: ResolvedFormID(plugin: plugin, objectID: objectID)
                )
            else { return noObject(call, "\(name) needs the alchemy bridge and a form") }
            return body(call, bridge, item)
        }
        registry.register(native)
    }
}
