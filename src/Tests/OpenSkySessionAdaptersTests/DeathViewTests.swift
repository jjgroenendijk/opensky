// The dead a condition counts, with what a `Reset` changed in the count of a base.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkySessionAdapters
import OpenSkyWorldState
import Testing

@MainActor
struct DeathViewTests {
    private static let base = FormID(0x50)

    /// Another base keeps the death of an actor that a `Reset` brought back.
    @Test func aResetChangesTheCountAndNotTheDead() {
        var view = DeathView()
        view.note(.generated(1), isDead: true, change: 0, base: Self.base)
        view.note(.generated(2), isDead: false, change: 1, base: Self.base)
        #expect(view.dead == [.generated(1)])
        #expect(view.counts == [Self.base: 2])
        view.note(.generated(3), isDead: true, change: -1, base: Self.base)
        #expect(view.counts == [Self.base: 2])
        view.note(.generated(4), isDead: true, change: 0, base: nil)
        #expect(view.dead.count == 3)
        #expect(view.counts == [Self.base: 2])
    }

    /// The death of an actor placed with a temporary base does not count for the record.
    @Test func aTemporaryBaseTakesTheDeathFromTheRecord() {
        let store = WorldStateStore()
        for key in [ReferenceKey.generated(1), .generated(2)] {
            store.set(ActorDeathState(isDead: true), for: key)
        }
        store.set(PlacedTemporaryBase(base: .generated(9)), for: .generated(2))
        store.set(ActorDeathState(isDead: false), for: .generated(3))
        var view = DeathView()
        for key in store.sortedDirtyKeys() {
            guard let delta = store.delta(for: key) else { continue }
            view.note(key, delta: delta) { _ in Self.base }
        }
        #expect(view.dead == [.generated(1), .generated(2)])
        #expect(view.counts == [Self.base: 1])
    }
}
