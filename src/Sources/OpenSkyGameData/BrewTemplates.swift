// The records a brewed potion and a brewed poison copy, the Default Objects `BAPO` and `BAPS`.
// See docs/skyrim/items/alchemy.md#the-made-item.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The two templates, in the load-order space.
nonisolated public struct BrewTemplates: Equatable, Sendable {
    public var potion: FormID?
    public var poison: FormID?

    public init(potion: FormID? = nil, poison: FormID? = nil) {
        self.potion = potion
        self.poison = poison
    }

    init(loadOrder: LoadOrderPlugins) {
        let objects = loadOrder.defaultObjects()
        potion = objects["BAPO"]
        poison = objects["BAPS"]
    }
}

nonisolated extension ItemDefinitionStore {
    /// The record a brew copies: its model, sounds, keywords, and weight.
    public func brewTemplate(isPoison: Bool) -> Ingestible? {
        (isPoison ? brewTemplates.poison : brewTemplates.potion)
            .flatMap { ingestibles[$0.rawValue] }
    }
}
