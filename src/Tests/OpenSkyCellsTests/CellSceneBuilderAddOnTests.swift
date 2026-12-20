// The world load reads every ADDN once and loads the always-loaded add-on models
// (docs/skyrim/formats/visual-effects.md#addn). Synthetic fixtures only.

import Foundation
@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldTesting
import Testing

extension CellSceneBuilderTests {
    private func addOn(_ formID: UInt32, index: UInt32, flags: UInt16) -> Data {
        ESMFixture.recordBytes("ADDN", formID: formID, fields: [
            ("MODL", ESMFixture.zstring("fx\(index).nif")), ("DATA", ESMFixture.u32(index)),
            ("DNAM", ESMFixture.u16(40, flags))
        ])
    }

    @Test(.enabled(if: Self.hasDevice)) func preparingTheIndexesReadsEveryAddOn() throws {
        let device = try #require(Self.device)
        let bytes = plugin() + ESMFixture.topGroup(
            "ADDN",
            contents: addOn(0x900, index: 1, flags: AddonNode.alwaysLoadedFlag)
                + addOn(0x901, index: 2, flags: AddonNode.masterParticleSystemFlag)
        )
        let builder = try makeBuilder(pluginData: bytes, device: device)
        builder.prepareIndexes(worldspace: nil)
        let models = builder.objectBuilder.addOnModelIndexBuildingIfNeeded()
        #expect(models.values.filter(\.isAlwaysLoaded).map(\.path) == ["fx1.nif"])
        #expect(models.values.filter(\.sharesMasterParticles).map(\.path) == ["fx2.nif"])
    }
}
