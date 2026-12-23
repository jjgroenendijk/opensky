// The references that make a scene complex
// (docs/skyrim/formats/body-parts.md#blood-around-a-hit).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated extension CellSceneBuilder.CellInstanceResolver {
    /// How many of `refs` place the default object "Complex Scene Object".
    func complexSceneObjects(in refs: [PlacedReference]) -> Int {
        guard let object = complexSceneObjectBuildingIfNeeded() else { return 0 }
        return refs.count { $0.base == object }
    }

    /// `DOBJ` tag `CMPX`, merged over every plugin, the last one winning.
    private func complexSceneObjectBuildingIfNeeded() -> FormID? {
        if let known = owner.caches.complexSceneObject {
            return known
        }
        let loadOrder = owner.recordIndex.loadOrderIndexBuildingIfNeeded().loadOrder
        var skipped = SkippedRecords()
        let versions = loadOrder.decodeEveryVersion(of: "DOBJ", skipped: &skipped) {
            try DefaultObjects(record: $0)
        }
        owner.records.noteSkipped(skipped)
        let entries = versions.keys.sorted().flatMap { versions[$0] ?? [] }
            .compactMap { $0.entry(tag: "CMPX")?.object }
        let object = entries.last.flatMap { $0.isNull ? nil : $0 }
        owner.caches.complexSceneObject = .some(object)
        return object
    }
}
