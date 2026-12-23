// What an actor eats, and the real food it uses up
// (docs/skyrim/ai/sandbox.md#the-eat-procedure).

import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `AIPackageFoodAdapter` reads from the session.
@MainActor
public protocol AIPackageFoodHost: AnyObject, SendableMetatype {
    var idleWorld: any IdleWorldPort { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

struct AIPackageFoodAdapter {
    let game: any AIPackageFoodHost

    func eat(_ actor: ReferenceKey, _ meal: PackageMeal) -> SandboxMealIdle {
        switch meal {
        case .defaultFood:
            return game.idleWorld.idles.eat(actor, food: nil)
        case let .form(form):
            guard let food = game.scripts.bridge?.formIDResolver?.resolve(form)
            else { return .noFood }
            return game.idleWorld.idles.eat(actor, food: food)
        }
    }

    /// The game uses the item the normal way, and the procedure then eats the same item once
    /// more. Only the first use sends the equip events.
    func takeFood(_ selector: Package.Target, for actor: ReferenceKey) -> PackageFoodTake {
        guard mayEat(actor) else { return .notYet }
        guard
            let item = firstItem(matching: selector, of: actor),
            game.magic.itemUse.feed(actor, item)
        else { return .noFood }
        game.scripts.bridge?.queueItemEaten(item, by: actor)
        _ = game.magic.itemUse.feed(actor, item)
        return .took(item)
    }

    /// The actor must sit, or stand still.
    private func mayEat(_ actor: ReferenceKey) -> Bool {
        game.idleWorld.idles.furnitureResolution.uses[actor]?.sitState == .sitting
            || game.streamer.isActorWalking(actor) == false
    }

    private func firstItem(matching selector: Package.Target, of actor: ReferenceKey) -> FormID? {
        guard
            let inventory = game.inventory.runtime?.inventory,
            let holder = game.streamer.inventoryHolder(of: actor)
        else { return nil }
        let items = inventory.baselines.items
        return inventory.inventory(of: holder).stacks.map(\.item).first { item in
            guard selector.kind == .objectType else { return item == FormID(selector.value) }
            return PackageObjectType.matches(selector.value, PackageObjectFacts(
                item: item, items: items,
                recordType: game.streamer.placedRecords?.recordType(ofBase: item)
            ))
        }
    }
}
