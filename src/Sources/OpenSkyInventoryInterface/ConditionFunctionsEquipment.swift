// Equipment condition functions, indices from xEdit wbDefinitionsTES5.pas: 41
// GetClothingValue, 108 GetWeaponAnimType, 109 IsWeaponSkillType, 398 IsWeaponInList,
// 465 GetKeywordItemCount, 597 GetEquippedItemType, 664 GetReplacedItemType, 682
// WornHasKeyword, 706 HasBoundWeaponEquipped, 722 WornApparelHasKeywordCount.
// See docs/skyrim/scripting/condition-functions-world.md#equipment.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated enum ConditionFunctionsEquipment {
    static func installEquipment(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(
            index: 597, name: "GetEquippedItemType", parameter1: .integer
        ) { call in
            let source = call.parameter1?.asInt32 ?? 0
            return equipment(call) { Float($0.itemType(source: source)) }
        })
        // OpenSky keeps no record of the item an equip replaced, so this answers 0.
        registry.register(ConditionFunction(
            index: 664, name: "GetReplacedItemType", parameter1: .integer
        ) { call in
            equipment(call) { _ in 0 }
        })
        registry.register(ConditionFunction(
            index: 706, name: "HasBoundWeaponEquipped", parameter1: .integer
        ) { call in
            let hand = call.parameter1?.asInt32 ?? 0
            return equipment(call) { ConditionFunctions.isTrue($0.holdsBoundWeapon(hand: hand)) }
        })
        registry.register(ConditionFunction(index: 108, name: "GetWeaponAnimType") { call in
            equipment(call) { Float($0.rightWeapon?.animationType?.rawValue ?? 0) }
        })
        registry.register(ConditionFunction(
            index: 109, name: "IsWeaponSkillType", parameter1: .integer
        ) { call in
            let skill = call.parameter1?.asInt32
            return equipment(call) {
                ConditionFunctions.isTrue(skill != nil && $0.rightWeapon?.skill == skill)
            }
        })
        // The worn value of armour and clothing together.
        registry.register(ConditionFunction(index: 41, name: "GetClothingValue") { call in
            equipment(call) { facts in
                Float(facts.items.filter(\.isApparel).reduce(0) { $0 + Int($1.value) })
            }
        })
        installEquipmentKeywords(&registry)
    }

    private static func installEquipmentKeywords(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(
            index: 682, name: "WornHasKeyword", parameter1: .formID
        ) { call in
            guard let keyword = call.parameter1?.asFormID else {
                return .failure(.unresolvedParameter(682))
            }
            return equipment(call) { ConditionFunctions.isTrue($0.apparel(with: keyword) > 0) }
        })
        registry.register(ConditionFunction(
            index: 722, name: "WornApparelHasKeywordCount", parameter1: .formID
        ) { call in
            guard let keyword = call.parameter1?.asFormID else {
                return .failure(.unresolvedParameter(722))
            }
            return equipment(call) { Float($0.apparel(with: keyword)) }
        })
        registry.register(ConditionFunction(
            index: 465, name: "GetKeywordItemCount", parameter1: .formID
        ) { call in
            guard let keyword = call.parameter1?.asFormID else {
                return .failure(.unresolvedParameter(465))
            }
            return call.referenceKey().flatMap { holder in
                guard let count = call.context.inventory.count(ofKeyword: keyword, in: holder)
                else { return .failure(.unavailableData(.inventory)) }
                return .success(Float(count))
            }
        })
        registry.register(ConditionFunction(
            index: 398, name: "IsWeaponInList", parameter1: .formID
        ) { call in
            guard
                let parameter = call.parameter1,
                let store = call.context.data.formLists,
                let plugin = call.context.data.sourcePlugin,
                let list = store.resolvedID(parameter.asFormID, fromPlugin: plugin),
                store.formList(list) != nil
            else { return .failure(.unavailableData(.formList)) }
            return equipment(call) { facts in
                let weapon = facts.rightWeapon.flatMap {
                    store.resolvedID($0.item, fromPlugin: plugin)
                }
                return ConditionFunctions
                    .isTrue(weapon.map { store.contains($0, in: list) } ?? false)
            }
        })
    }

    /// One read of the run-on actor's equipment; no data is `.unavailableData(.inventory)`.
    private static func equipment(
        _ call: ConditionCall,
        read: (ActorEquipmentFacts) -> Float
    ) -> Result<Float, ConditionFailure> {
        call.referenceKey().flatMap { actor in
            guard let facts = call.context.inventory.equipment(of: actor) else {
                return .failure(.unavailableData(.inventory))
            }
            return .success(read(facts))
        }
    }
}
