// Worldspaces over the whole load order. A `WRLD` override replaces the earlier record, but
// its `MHDT` only when it has one (docs/skyrim/formats/world-records.md).

import OpenSkyFormatsCore

nonisolated extension LoadOrderPlugins {
    /// The winning `WRLD` records by load-order FormID, each with the `MHDT` of the last
    /// plugin that has one.
    public func worldspaces(skipped: inout SkippedRecords) -> [UInt32: Worldspace] {
        var worlds = indexRecordsInParallel(of: "WRLD", skipped: &skipped) { record, localized in
            try Worldspace(record: record, localized: localized)
        }
        guard worlds.values.contains(where: { $0.details.maxHeights == nil }) else {
            return worlds
        }
        // The first pass noted a record that does not decode, so this one keeps no notes.
        var noted = SkippedRecords()
        let heights = indexRecordsInParallel(of: "WRLD", skipped: &noted) { record in
            try WorldspaceDetails.maxHeights(record: record)
        }
        for (world, maxHeights) in heights {
            worlds[world]?.details.maxHeights = maxHeights
        }
        return worlds
    }
}
