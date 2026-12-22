// The loaded world data answers the records port with the stores it holds.

import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import Testing

struct WorldDataStoresRecordsTests {
    @Test func storesTheWorldHasNotLoadedAreMissing() {
        let records: any WorldRecordsPort = WorldDataStores(
            scriptFormIDResolver: FormIDResolver(pluginName: "Base.esm", masters: [])
        )
        #expect(records.locationKeywords == nil)
        #expect(records.leveledScriptEdits == nil)
        #expect(records.questStore == nil)
        #expect(WorldDataStores(
            scriptFormIDResolver: FormIDResolver(pluginName: "Base.esm", masters: [])
        ).weatherStore == nil)
    }

    @Test func theLockpickComesFromTheLockData() {
        var stores = WorldDataStores(
            scriptFormIDResolver: FormIDResolver(pluginName: "Base.esm", masters: [])
        )
        #expect(stores.lockpickItem == nil)
        stores.rules.lockTrapData.lockpickItem = FormID(0xA)
        #expect(stores.lockpickItem == FormID(0xA))
    }

    @Test func theEncounterZonesComeFromTheRules() {
        var stores = WorldDataStores(
            scriptFormIDResolver: FormIDResolver(pluginName: "Base.esm", masters: [])
        )
        #expect(stores.encounterZones == nil)
        stores.rules.encounterZoneStore = EncounterZoneStore(plugins: [])
        #expect(stores.encounterZones != nil)
    }
}
