// What a scroll's item card says about its main effect.
// See docs/skyrim/ui/item-card.md#scrolls.

import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated enum ScrollCard {
    private static let healthValues = indices(["Health", "Heal Rate", "Heal Rate Mult"])
    private static let magickaValues = indices(["Magicka", "Magicka Rate", "Magicka Rate Mult"])
    private static let otherType = 2

    private static func indices(_ names: [String]) -> Set<Int32> {
        Set(names.compactMap(ActorValueIdentity.index(named:)))
    }

    /// The card's `potionType` for an effect on `actorValue`.
    static func potionType(actorValue: Int32?) -> Int {
        guard let actorValue else { return otherType }
        if healthValues.contains(actorValue) {
            return 0
        }
        return magickaValues.contains(actorValue) ? 1 : otherType
    }

    static func mainActorValue(
        of scroll: Scroll, effects store: MagicEffectStore, plugin: String
    ) -> Int32? {
        let casting = scroll.data?.castingType ?? .fireAndForget
        let effects = store.resolvedEffects(
            scroll.effects, fromPlugin: plugin, castingType: casting
        )
        return MainMagicEffect.index(of: effects, concentration: casting == .concentration)
            .flatMap { effects[$0].effect?.effect.data?.relatedActorValue }
    }
}
