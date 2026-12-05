// A carried light takes the left hand in the equipment catalogue; a fixed light takes nothing.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct TorchEquipmentTests {
    private static func light(_ formID: UInt32, flags: UInt32) -> Data {
        var data = Data(count: 12)
        data.appendUInt32(flags)
        data.append(Data(count: 24))
        data.appendUInt32(4)
        data.appendFloat32(2)
        return ESMFixture.record(
            "LIGH", formID: formID,
            data: ESMFixture.field("DATA", data)
        )
    }

    @Test func aCarriedLightIsALeftHandItemAndAFixedLightIsNot() throws {
        let file = try ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup(
            "LIGH", contents: Self.light(0xC00, flags: 0x2) + Self.light(0xC01, flags: 0)
        ))
        let catalog = EquipmentCatalog.build(from: LoadOrderPlugins(file: file))
        #expect(catalog.occupancy(of: FormID(0xC00)).hands == .leftHand)
        #expect(catalog.occupancy(of: FormID(0xC01)).isEmpty)
    }
}
