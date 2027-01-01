import Foundation

// The places of resident references, which every condition build reads, are built once
// per set of resident cells and player cell.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
@testable import OpenSkySessionAdapters
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct RuntimeStateReferencePlacesTests {
    private let host = SessionHost()

    private func world() -> RuntimeStateWorldAdapter {
        host.fakeStreamer.residents.residentReferencePlacesResult = ReferencePlaces()
        return RuntimeStateWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
    }

    @Test func buildsWithTheSameCellsReuseThePlaces() {
        let world = world()
        _ = world.conditionData()
        _ = world.conditionData()
        #expect(host.fakeStreamer.residents.residentReferencePlacesCallCount == 1)
    }

    @Test func theEditorLocationIsTheResidentCellsLocationWithoutThePlayer() {
        let guardKey = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
        let town = ResolvedFormID(plugin: "Base.esm", objectID: 0x10)
        var places = ReferencePlaces()
        places.locations = [guardKey: town, .player: town]
        let locations = RuntimeStateCoreAdapter.editorLocations(places: places, store: nil)
        #expect(locations == [guardKey: town])
    }

    @Test func aNewPlayerCellOrReferenceCountBuildsThePlacesAgain() {
        let world = world()
        _ = world.conditionData()
        host.fakeStreamer.currentCellLocation = .interior(FormID(0x60))
        _ = world.conditionData()
        host.fakeStreamer.residentReferenceCount = 3
        _ = world.conditionData()
        #expect(host.fakeStreamer.residents.residentReferencePlacesCallCount == 3)
    }

    @Test func theDataHoldsTheFormsThatScriptsAdded() {
        let world = world()
        let list = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
        let form = ReferenceKey.plugin(name: "base.esm", objectID: 0x40)
        #expect(world.conditionData().addedListEntries.isEmpty)
        host.fakeWorldState.sortedDirtyKeysResult = [list]
        host.fakeWorldState.componentResult = ScriptedReferenceState(addedForms: [form, nil])
        host.fakeWorldState.revisionResult += 1
        #expect(world.conditionData().addedListEntries == [list: [form]])
    }
}
