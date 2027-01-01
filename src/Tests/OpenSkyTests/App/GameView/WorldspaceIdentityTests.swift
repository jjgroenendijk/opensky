// The loaded world data answers the actor adapters with the identity of each worldspace.

import OpenSkyActorAdapters
import OpenSkyCells
import OpenSkyFormatsESM
import Testing

@MainActor
struct WorldspaceIdentityTests {
    @Test func worldDataWithoutMenuRecordsKnowsNoWorldspace() {
        let records: any ActorRecordsPort = WorldDataStores(
            scriptFormIDResolver: FormIDResolver(pluginName: "Base.esm", masters: [])
        )
        #expect(records.worldspaceIDs.isEmpty)
        #expect(records.dragonMountWorldspaces == nil)
        #expect(!records.fliesTamedDragonsFast(inWorldspace: "Tamriel"))
    }
}
