// Who may start Telekinesis and Grab Actor (docs/skyrim/physics/grab.md#magic-holds).

import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CasterHoldRefusalTests {
    private static let effect: UInt32 = 0x0040
    private static let spell: UInt32 = 0x0400

    private let world = FakeCasterWorld()
    private let runtime: CasterRuntime

    init() throws {
        let store = WorldStateStore()
        let (spellbook, _) = try SpellbookFixture.runtime(store: store, extraRecords: [
            SpellbookFixture.magicEffect(
                formID: Self.effect, editorID: "Telekinesis",
                data: SpellbookFixture.effectData(archetype: 20)
            ),
            SpellbookFixture.spell(
                formID: Self.spell, editorID: "TelekinesisSpell",
                equipType: SpellbookFixture.Slot.eitherHand,
                spit: SpellbookFixture.spit(type: 0, chargeTime: 0, casting: 2, delivery: 0),
                effects: [SpellbookFixture.EffectSpec(Self.effect, 0, 1)]
            )
        ])
        runtime = CasterRuntime(
            spellbook: spellbook, values: SpellbookFixture.values(store: store), world: world
        )
    }

    private func begin(on caster: ActorValueHolder) throws -> SpellCastFailure? {
        let key = SpellbookFixture.key(Self.spell)
        runtime.spellbook.learn(key, on: caster)
        try runtime.spellbook.equip(key, in: .right, on: caster)
        return runtime.begin(.right, on: caster).failure
    }

    @Test func aPlayerWithEmptyHandsMayStart() throws {
        #expect(try begin(on: .player) == nil)
        #expect(runtime.refusedHolds.isEmpty)
    }

    @Test func aPlayerWhoHoldsSomethingIsRefused() throws {
        world.playerHoldsSomething = true
        #expect(try begin(on: .player) == .alreadyHolding)
        #expect(runtime.refusedHolds == [.player])
    }

    @Test func onlyThePlayerMayStart() throws {
        let npc = ActorValueHolder(
            key: .generated(9), subject: .actor(base: FormID(0x0F01)), cell: nil
        )
        #expect(try begin(on: npc) == .playerOnly)
        #expect(runtime.refusedHolds == [npc.key])
    }
}
