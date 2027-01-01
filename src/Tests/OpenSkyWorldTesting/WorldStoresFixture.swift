// The loaded data of a session with only the stores a test names.

public import OpenSkyCells
import OpenSkyFormatsESM
public import OpenSkyGameData

public enum WorldStoresFixture {
    public static func stores(
        pluginName: String, locations: LocationStore?
    ) -> WorldDataStores {
        var stores = WorldDataStores(
            scriptFormIDResolver: FormIDResolver(pluginName: pluginName, masters: [])
        )
        stores.locationStore = locations
        return stores
    }
}
