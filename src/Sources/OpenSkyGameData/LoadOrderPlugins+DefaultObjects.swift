// The default objects of a load order. Every plugin's copy of the record counts, joined by tag.
// See docs/skyrim/formats/records.md#dobj.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated extension LoadOrderPlugins {
    /// The object of each tag, in the load-order space. The last plugin with the tag wins, and
    /// its null entry clears the tag.
    public func defaultObjects() -> [String: FormID] {
        var skipped = SkippedRecords()
        let versions = decodeEveryVersion(of: "DOBJ", skipped: &skipped) {
            try DefaultObjects(record: $0)
        }
        var objects: [String: FormID] = [:]
        for version in versions.keys.sorted().flatMap({ versions[$0] ?? [] }) {
            for entry in version.entries {
                objects[entry.tag.description] = entry.object
            }
        }
        return objects
    }
}
