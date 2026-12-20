// The loaded references of the weathers' sky statics, for their fade
// (docs/skyrim/sky/weather-events.md#sky-statics).

import OpenSkyCells
public import OpenSkyFormatsESM

extension CellStreamer {
    /// Each loaded sky static reference with its base.
    public var skyStaticReferences: [UInt32: FormID] {
        var all = interiorScene?.skyStatics ?? [:]
        for scene in composition.cells.values where !scene.skyStatics.isEmpty {
            all.merge(scene.skyStatics) { kept, _ in kept }
        }
        return all
    }
}
