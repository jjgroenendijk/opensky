import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

/// Keeps which carried spells are live, with no effects behind them.
final class FakeCarriedSpells: CarriedSpellControl {
    private(set) var live: Set<ReferenceKey> = []

    func startAdded(_ spell: ReferenceKey, on _: ActorValueHolder) -> Bool {
        live.insert(spell).inserted
    }

    func contract(_ disease: ReferenceKey, on _: ActorValueHolder) -> Bool {
        live.insert(disease).inserted
    }

    func endRemoved(_ spell: ReferenceKey, on _: ActorValueHolder) {
        live.remove(spell)
    }

    func startRecordSpells(on _: ActorValueHolder) {}
}
