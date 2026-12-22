// The dead a condition counts, with what a `Reset` changed in the count of a base.

import OpenSkyFormatsESM
@testable import OpenSkySessionAdapters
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
}
