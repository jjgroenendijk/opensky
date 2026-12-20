// `InterruptCast` stops each hand of the caster that holds a spell
// (docs/skyrim/scripting/papyrus-world-reads.md).

import OpenSkyFeaturesTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CasterInterruptTests {
    @Test func anInterruptStopsTheChargingHand() throws {
        let store = WorldStateStore()
        let (spellbook, _) = try SpellbookFixture.runtime(store: store)
        let runtime = CasterRuntime(
            spellbook: spellbook, values: SpellbookFixture.values(store: store),
            world: FakeCasterWorld()
        )
        let key = SpellbookFixture.key(SpellbookFixture.Spell.firebolt)
        spellbook.learn(key, on: .player)
        try spellbook.equip(key, in: .right, on: .player)
        #expect(runtime.interruptCasts(on: .player) == 0)

        runtime.begin(.right, on: .player)
        runtime.advance(delta: 0.1, on: .player)
        #expect(runtime.state(of: .right).spell != nil)

        #expect(runtime.interruptCasts(on: .player) == 1)
        #expect(runtime.state(of: .right).spell == nil)
    }
}
