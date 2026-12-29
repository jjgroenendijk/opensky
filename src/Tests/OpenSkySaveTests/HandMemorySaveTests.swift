// HNDM chunk: what the hands get back survives a save, and empty hands write no chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventoryInterface
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct HandMemorySaveTests {
    private let owner = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_2345)
    private let flames = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_2FCD)
    private let sword = HeldForm.item(FormID(0x0001_2EB7))
    private let shield = HeldForm.item(FormID(0x0001_2EB6))

    private func snapshot(_ memory: HandMemoryState) -> WorldStateSnapshot {
        OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: owner, cell: .interior(FormID(0x0000_1D00)),
                    components: [memory.erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
    }

    @Test func everyPartOfTheMemorySurvives() throws {
        var memory = HandMemoryState(remembered: HeldForms(left: shield, right: sword))
        memory.underBound = HeldForms(right: .spell(flames))
        memory.aside = HandsAside(
            left: flames, right: nil, remembered: HeldForms(left: .spell(flames), right: sword)
        )
        let original = snapshot(memory)
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot == original)
        #expect(file.snapshot[owner]?.component(HandMemoryState.self) == memory)
    }

    @Test func theHandsLastSeenAreNotSaved() throws {
        let memory = HandMemoryState(
            remembered: HeldForms(right: sword), seen: HeldForms(left: shield)
        )
        let data = OpenSkySaveFixture.encode(snapshot(memory))
        let read = try OpenSkySaveDecoder.decode(data).snapshot[owner]?
            .component(HandMemoryState.self)
        #expect(read == HandMemoryState(remembered: HeldForms(right: sword)))
    }

    @Test func anEmptyMemoryWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(
            snapshot(HandMemoryState(seen: HeldForms(right: sword)))
        )
        #expect(data.range(of: Data("HNDM".utf8)) == nil)
    }
}
