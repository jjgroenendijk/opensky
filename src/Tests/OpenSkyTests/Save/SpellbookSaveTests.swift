// The `SPLB` chunk: spellbook round trip, the readied-hand invariant after a
// load, and an absent chunk keeping a save without spells byte-identical.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyMagicInterface
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct SpellbookSaveTests {
    private let healing = SpellbookFixture.key(SpellbookFixture.Spell.healing)
    private let master = SpellbookFixture.key(SpellbookFixture.Spell.masterHeal)
    private let tome = SpellbookFixture.key(SpellbookFixture.Book.healingTome)
    private let power = SpellbookFixture.key(SpellbookFixture.Spell.dragonskin)

    /// The encoder's two required header arguments, from the shared fixture, so
    /// every call here differs only in the snapshot.
    private static func encode(_ snapshot: WorldStateSnapshot) -> Data {
        OpenSkySaveEncoder.encode(
            snapshot: snapshot,
            fingerprint: OpenSkySaveFixture.fingerprint,
            metadata: OpenSkySaveFixture.metadata
        )
    }

    private func roundTrip(_ state: SpellbookState) throws -> SpellbookState? {
        let store = WorldStateStore()
        store.set(state, for: .player, in: nil)
        let data = Self.encode(store.snapshot())
        let file = try OpenSkySaveDecoder.decode(data)
        return file.snapshot.entries.first { $0.key == ReferenceKey.player }?
            .delta.component(SpellbookState.self)
    }

    @Test func aWholeSpellbookSurvivesTheRoundTrip() throws {
        let state = SpellbookState(
            known: [healing, master, power],
            readBooks: [tome],
            leftHand: master,
            rightHand: master,
            powerDays: [power: 7]
        )

        let restored = try #require(try roundTrip(state))

        #expect(restored == state)
        #expect(restored.known == [healing, master, power].sorted())
        #expect(restored.hasRead(tome))
        #expect(restored.spell(in: .left) == master)
        #expect(restored.spell(in: .right) == master)
        #expect(restored.hasSpentPower(power, onDay: 7))
    }

    @Test func aSessionThatLearnedNothingWritesNoChunk() {
        let store = WorldStateStore()

        let data = Self.encode(store.snapshot())

        #expect(!data.contains(Data(OpenSkySaveFormat.ChunkTag.spellbooks.utf8)))
    }

    /// Both readied hands come back, and forgetting the spell empties them.
    @Test func forgettingARestoredSpellEmptiesItsHands() throws {
        let state = SpellbookState(known: [healing], leftHand: healing, rightHand: healing)
        let store = WorldStateStore()
        store.set(state, for: .player, in: nil)
        let data = Self.encode(store.snapshot())
        let file = try OpenSkySaveDecoder.decode(data)
        let restored = try #require(
            file.snapshot.entries
                .first { $0.key == ReferenceKey.player }?
                .delta.component(SpellbookState.self)
        )

        #expect(restored == state)
        let forgotten = restored.forgetting(healing)

        #expect(forgotten.leftHand == nil)
        #expect(forgotten.rightHand == nil)
        #expect(forgotten.isEmpty)
    }

    /// A spellbook is the only delta an actor has, so its entry has to be added
    /// to the snapshot rather than laid over an existing `RDLT` one.
    @Test func aSpellbookOnlyActorGetsAnEntryOfItsOwn() throws {
        let store = WorldStateStore()
        let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x1234)
        store.set(SpellbookState(known: [healing]), for: actor, in: nil)

        let file = try OpenSkySaveDecoder.decode(Self.encode(store.snapshot()))

        let entry = try #require(file.snapshot.entries.first { $0.key == actor })
        #expect(entry.delta.component(SpellbookState.self)?.known == [healing])
    }
}
