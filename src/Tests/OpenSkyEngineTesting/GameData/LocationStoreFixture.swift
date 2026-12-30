// One location, Barrow (LCTN 0x500), with two boss references, 0x700 and 0x701, and a
// DOBJ that names the boss type and the clearable keyword.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsTesting
public import OpenSkyGameData

public enum LocationStoreFixture {
    public static let plugin = "Test.esm"
    public static let bossType: UInt32 = 0x600
    public static let clearable: UInt32 = 0x900
    public static let barrow = ResolvedFormID(plugin: plugin, objectID: 0x500)
    public static let bosses = [key(0x700), key(0x701)]

    public static func key(_ id: UInt32) -> ReferenceKey {
        ReferenceKey(resolved: ResolvedFormID(plugin: plugin, objectID: id))
    }

    /// The store, with `keywords` and the `MNAM` world marker on the location itself.
    public static func store(
        keywords: [UInt32],
        worldMarker: UInt32? = nil,
        horseMarker: UInt32? = nil,
        name: String? = nil
    ) throws -> LocationStore {
        var dobj = Data()
        for (tag, object) in [("LRTB", bossType), ("KWDO", clearable)] {
            dobj.append(contentsOf: tag.utf8)
            dobj.appendUInt32(object)
        }
        let special = ESMFixture.words([bossType, 0x700, 0x3C, 0, bossType, 0x701, 0x3C, 0])
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("Barrow"))
            + ESMFixture.field("LCSR", special)
        if let name {
            fields += ESMFixture.field("FULL", ESMFixture.zstring(name))
        }
        if !keywords.isEmpty {
            fields += ESMFixture.field("KSIZ", ESMFixture.words([UInt32(keywords.count)]))
                + ESMFixture.field("KWDA", ESMFixture.words(keywords))
        }
        if let worldMarker {
            fields += ESMFixture.field("MNAM", ESMFixture.words([worldMarker]))
        }
        if let horseMarker {
            fields += ESMFixture.field("NAM0", ESMFixture.words([horseMarker]))
        }
        let data = ESMFixture.tes4()
            + ESMFixture.topGroup("DOBJ", contents: ESMFixture.record(
                "DOBJ", formID: 0x31, data: ESMFixture.field("DNAM", dobj)
            ))
            + ESMFixture.topGroup("LCTN", contents: ESMFixture.record(
                "LCTN", formID: 0x500, data: fields
            ))
        return try LocationStore(plugins: [(plugin, ESMFile(data: data))])
    }
}
