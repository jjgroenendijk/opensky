// The TMPR and ICPY save chunks: item copies survive a round trip, and plain copies
// write no chunk.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyInventoryInterface
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

struct TemperedItemSaveTests {
    private let owner = ReferenceKey.player
    private let sword = FormID(0x0001_2EB7)

    /// A renamed, poisoned copy the menu chose: the name, poison, and mark ride in `ICPY`.
    private static var namedPoisonedCopy: ItemCopy {
        var copy = ItemCopy()
        copy.name = "Biter"
        copy.poison = WeaponPoison(poison: FormID(0x0003_EB2E), doses: 2)
        copy.isChosen = true
        return copy
    }

    private func encode(_ state: ItemCopyState) -> Data {
        let snapshot = WorldStateSnapshot(
            entries: [
                OpenSkySaveFixture.entry(key: owner, cell: nil, components: [state.erased])
            ],
            nextGeneratedSequence: 1,
            sequence: 1
        )
        return OpenSkySaveEncoder.encode(
            snapshot: snapshot,
            fingerprint: OpenSkySaveFixture.fingerprint,
            metadata: OpenSkySaveFixture.metadata
        )
    }

    @Test func temperedCopiesSurviveARoundTrip() throws {
        let state = ItemCopyState(levels: [sword.rawValue: [1, 4]])
        let file = try OpenSkySaveDecoder.decode(encode(state))
        let restored = file.snapshot.entries.first { $0.key == owner }?
            .delta.component(ItemCopyState.self)
        #expect(restored == state)
        #expect(restored?.levels(of: sword, held: 3) == [4, 1, 0])
    }

    /// A soul, a spent charge, and a made enchantment ride in `ICPY`, which replaces the
    /// level-only `TMPR` state on load.
    @Test func everyCopyFieldSurvivesARoundTrip() throws {
        let gem = FormID(0x0002_E4E2)
        let state = ItemCopyState(copies: [
            sword.rawValue: [
                ItemCopy(level: 2, charge: 120, enchantment: FormID(0xFF00_0001)),
                ItemCopy(level: 1),
                Self.namedPoisonedCopy
            ],
            gem.rawValue: [ItemCopy(soul: 1)]
        ])
        let file = try OpenSkySaveDecoder.decode(encode(state))
        let restored = file.snapshot.entries.first { $0.key == owner }?
            .delta.component(ItemCopyState.self)
        #expect(restored == state)
        #expect(restored?.copies(of: gem, held: 2) == [ItemCopy(soul: 1), .plain])
        #expect(encode(state).contains(Data("ICPY".utf8)))
        #expect(!encode(ItemCopyState(levels: [sword.rawValue: [2]])).contains(Data("ICPY".utf8)))
    }

    /// The script keys follow the outfits, which are written also when there are none.
    @Test func scriptKeysSurviveARoundTrip() throws {
        var numbered = ItemCopy()
        numbered.script = .generated(12)
        var persistent = ItemCopy(level: 2)
        persistent.script = .plugin(name: "skyrim.esm", objectID: 0x0ABC)
        for outfit in [nil, FormID(0x0002_0001)] {
            numbered.outfit = outfit
            let state = ItemCopyState(copies: [sword.rawValue: [numbered, persistent]])
            let file = try OpenSkySaveDecoder.decode(encode(state))
            let restored = file.snapshot.entries.first { $0.key == owner }?
                .delta.component(ItemCopyState.self)
            #expect(restored == state)
        }
    }

    /// Two books bound to two quests, one of them with a display name.
    @Test func questTextDataSurvivesARoundTrip() throws {
        let book = FormID(0x0001_ACFE)
        let texts = [
            ItemQuestText(message: FormID(0x500), quest: FormID(0x100), run: 2),
            ItemQuestText(message: nil, quest: FormID(0x200), run: 1)
        ]
        let copies = texts.map { text in
            var copy = ItemCopy()
            copy.questText = text
            return copy
        }
        let file = try OpenSkySaveDecoder.decode(
            encode(ItemCopyState(copies: [book.rawValue: copies]))
        )
        let restored = file.snapshot.entries.first { $0.key == owner }?
            .delta.component(ItemCopyState.self)
        #expect(restored?.copies(of: book, held: 3).map(\.questText) == texts + [nil])
    }

    /// A stack of five bought from a shelf: who owns it, and which reference it was.
    @Test func ownerAndReferenceSurviveARoundTrip() throws {
        var owned = ItemCopy()
        owned.owner = ItemOwner(form: FormID(0x0001_3BB9), rank: 2)
        var placed = ItemCopy(charge: 40)
        placed.owner = ItemOwner(form: FormID(0x0001_3BBA), data: 0x500)
        placed.reference = ItemReference(
            key: .plugin(name: "skyrim.esm", objectID: 0x1234), count: 5
        )
        let state = ItemCopyState(copies: [sword.rawValue: [owned, placed]])
        let file = try OpenSkySaveDecoder.decode(encode(state))
        let restored = file.snapshot.entries.first { $0.key == owner }?
            .delta.component(ItemCopyState.self)
        #expect(restored == state)
    }

    /// Which outfit made each copy, also for a copy that is plain apart from its mark.
    @Test func outfitMarksSurviveARoundTrip() throws {
        let boots = FormID(0x0001_2E4B)
        var made = ItemCopy()
        made.outfit = FormID(0x0005_7A1F)
        var tempered = ItemCopy(level: 3)
        tempered.outfit = FormID(0x0005_7A20)
        let state = ItemCopyState(copies: [
            sword.rawValue: [tempered, ItemCopy(level: 1), made], boots.rawValue: [made]
        ])
        let file = try OpenSkySaveDecoder.decode(encode(state))
        let restored = file.snapshot.entries.first { $0.key == owner }?
            .delta.component(ItemCopyState.self)
        #expect(restored == state)
    }

    /// An owner whose marked copies are gone keeps that fact, or plugin data would mark the
    /// copies it got later.
    @Test func anOwnerWithNoCopyLeftSurvivesARoundTrip() throws {
        let file = try OpenSkySaveDecoder.decode(encode(ItemCopyState()))
        let restored = file.snapshot.entries.first { $0.key == owner }?
            .delta.component(ItemCopyState.self)
        #expect(restored == ItemCopyState())
    }

    @Test func noQualityWritesNoChunk() {
        #expect(!encode(ItemCopyState()).contains(Data("TMPR".utf8)))
        #expect(encode(ItemCopyState()).contains(Data("ICPY".utf8)))
        #expect(encode(ItemCopyState(levels: [sword.rawValue: [2]]))
            .contains(Data("TMPR".utf8)))
    }
}
