// The cube map a cell's water reflects (docs/skyrim/rendering/water.md#which-cube-map).

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated extension CellSceneBuilder.CellWaterBuilder {
    /// The cell's `XWEM` inside, the worldspace's outside; nil when the file is missing.
    func environmentMap(cell: Cell?, worldspace: Worldspace?) -> String? {
        guard let fileSystem = owner.fileSystem else { return nil }
        return cubeMapSettings().cubeMap(
            cellMap: cell?.extras.waterEnvironmentMap,
            worldspaceMap: worldspace?.details.waterEnvironmentMap,
            isInterior: cell?.isInterior ?? false,
            exists: { fileSystem.exists($0) }
        )
    }

    private func cubeMapSettings() -> WaterCubeMapSettings {
        if let settings = owner.caches.waterCubeMapSettings {
            return settings
        }
        let strings = owner.localizedStrings
        let settings = WaterCubeMapSettings.resolve(
            store: GameSettingStore(plugins: owner.loadOrderPlugins)
        ) { strings?.scoped(to: $0.sourcePlugin).resolve($0.text) }
        owner.caches.waterCubeMapSettings = settings
        return settings
    }
}
