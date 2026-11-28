// A reference runs its base object's scripts as well as its own. Source: the Creation
// Kit wiki pages "Script" and "Reference" on scripts attached to base objects.

import Foundation

nonisolated extension [AttachedScript] {
    /// These reference scripts over `base` (docs/formats/vmad.md). An inherited reference
    /// script (value 1) adds its property values to the base's; any other same-named one
    /// replaces the base's. A base script with value 3 is dropped, and the rest run as local.
    public func overlaying(base: [AttachedScript]) -> [AttachedScript] {
        let base = base.compactMap(\.asBaseScript)
        guard !base.isEmpty else { return self }
        let own = Dictionary(map { ($0.name.lowercased(), $0) }) { first, _ in first }
        let merged = base.map { script in
            own[script.name.lowercased()].map { $0.over(script) } ?? script
        }
        let baseNames = Set(base.map { $0.name.lowercased() })
        return merged + filter { !baseNames.contains($0.name.lowercased()) }
    }
}

nonisolated extension AttachedScript {
    /// The low 3 bits of the flags byte, which the game reads as one value.
    var attachValue: UInt8 {
        flags.rawValue & 0x07
    }

    fileprivate var asBaseScript: AttachedScript? {
        guard attachValue != 3 else { return nil }
        return AttachedScript(name: name, flags: [], properties: properties)
    }

    fileprivate func over(_ base: AttachedScript) -> AttachedScript {
        guard attachValue == 1 else { return self }
        let names = Set(properties.map { $0.name.lowercased() })
        let kept = base.properties.filter { !names.contains($0.name.lowercased()) }
        return AttachedScript(name: name, flags: flags, properties: kept + properties)
    }
}
