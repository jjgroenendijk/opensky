// The location lists that say whether a reference outside the loaded area is disabled
// (docs/skyrim/formats/locations.md#enable-state-of-a-reference-that-is-not-loaded).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

@Suite("Location enable lists")
struct LocationEnableListsTests {
    private let child = ReferenceKey.plugin(name: "base.esm", objectID: 0x51)
    private let parent = ReferenceKey.plugin(name: "base.esm", objectID: 0x52)
    private let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x53)

    private func lists(opposite: Bool = false) -> LocationEnableLists {
        LocationEnableLists(
            initiallyDisabled: [child, other],
            parents: [child: .init(reference: parent, isOpposite: opposite)]
        )
    }

    private func answer(
        _ lists: LocationEnableLists, _ key: ReferenceKey,
        parentDisabled: Bool? = nil, saved: Bool? = nil
    ) -> Bool {
        lists.isDisabled(
            key, loadedParentIsDisabled: { _ in parentDisabled }, savedIsEnabled: { _ in saved }
        )
    }

    @Test func aLoadedParentDecides() {
        #expect(answer(lists(), child, parentDisabled: true))
        #expect(!answer(lists(), child, parentDisabled: false))
    }

    @Test func anOppositeChildInvertsItsParent() {
        #expect(!answer(lists(opposite: true), child, parentDisabled: true))
        #expect(answer(lists(opposite: true), child, parentDisabled: false))
    }

    /// The parent rule comes first, so the saved state and the list are not asked.
    @Test func aParentThatIsNotLoadedMeansNotDisabled() {
        #expect(!answer(lists(), child, saved: false))
    }

    @Test func theSavedStateWinsOverTheList() {
        #expect(!answer(lists(), other, saved: true))
        #expect(answer(lists(), parent, saved: false))
    }

    @Test func withoutSavedStateTheListDecides() {
        #expect(answer(lists(), other))
        #expect(!answer(lists(), parent))
    }

    /// `LCID` and `ACID` join, and so do `LCEP` and `ACEP`. A parent entry with a
    /// flags byte other than 0 is opposite.
    @Test func theStoreReadsTheListsOfEveryLocation() throws {
        var parentEntry = ESMFixture.words([0x51, 0x52])
        parentEntry.append(contentsOf: [1, 0, 0, 0])
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("Town"))
            + ESMFixture.field("ACEP", parentEntry)
            + ESMFixture.field("LCID", ESMFixture.words([0x53]))
            + ESMFixture.field("ACID", ESMFixture.words([0x54]))
        let data = ESMFixture.tes4(masters: []) + ESMFixture.topGroup(
            "LCTN", contents: ESMFixture.record("LCTN", formID: 0x10, data: fields)
        )
        let store = try LocationStore(plugins: [("Base.esm", ESMFile(data: data))])
        let found = store.listedEnableStates
        #expect(found.initiallyDisabled == [
            other, .plugin(name: "base.esm", objectID: 0x54)
        ])
        #expect(found.parents == [child: .init(reference: parent, isOpposite: true)])
    }
}
