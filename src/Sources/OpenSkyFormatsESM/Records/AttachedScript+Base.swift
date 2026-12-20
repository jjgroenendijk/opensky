// How a placed reference combines its scripts with its base object's, by the flags value
// of each entry (docs/skyrim/formats/vmad.md, "Header and scripts" and "Properties").

import Foundation
public import OpenSkyFormatsCore

nonisolated extension [AttachedScript] {
    /// These reference scripts over `base`. Value 1 merges properties into the base's
    /// script, 2 leaves the base's as it is, 3 keeps a removed entry so neither runs, and
    /// 4 to 7 run one script with no properties. Any other same-named entry replaces it.
    public func overlaying(base: [AttachedScript]) -> [AttachedScript] {
        let base = base.compactMap(\.asBaseScript).lastOfEachName
        let own = filter { $0.attachment != .inheritedUnchanged }.lastOfEachName
        let ownByName = Dictionary(own.map { ($0.nameKey, $0) }) { _, last in last }
        let merged = base.map { script in
            ownByName[script.nameKey].map { $0.over(script) } ?? script
        }
        let baseNames = Set(base.map(\.nameKey))
        return merged + own.filter { !baseNames.contains($0.nameKey) }.map(\.asLocal)
    }

    /// An `NPC_`'s own scripts with its template's added: a template script replaces an
    /// own script of the same name. Both lists follow the base-record rules.
    public func adding(template: [AttachedScript]) -> [AttachedScript] {
        let added = template.compactMap(\.asBaseScript).lastOfEachName
        let names = Set(added.map(\.nameKey))
        let own = compactMap(\.asBaseScript).lastOfEachName.filter { !names.contains($0.nameKey) }
        return own + added
    }

    /// The game keeps the last entry when one record lists a name twice.
    fileprivate var lastOfEachName: [AttachedScript] {
        var seen: Set<String> = []
        return reversed().filter { seen.insert($0.nameKey).inserted }.reversed()
    }
}

nonisolated extension AttachedScript {
    /// How a script entry joins the base's, from the low 3 bits of the flags byte, which
    /// the game reads as one value from 0 to 7 (docs/skyrim/formats/vmad.md).
    enum Attachment: Equatable {
        case local, inheritedChanged, inheritedUnchanged, inheritedRemoved, bare
    }

    var attachment: Attachment {
        if flags.contains(.bare) {
            return .bare
        }
        switch (flags.contains(.inherited), flags.contains(.removed)) {
        case (false, false): return .local
        case (true, false): return .inheritedChanged
        case (false, true): return .inheritedUnchanged
        case (true, true): return .inheritedRemoved
        }
    }

    fileprivate var nameKey: String {
        name.lowercased()
    }

    fileprivate var asBaseScript: AttachedScript? {
        guard attachment != .inheritedRemoved else { return nil }
        return AttachedScript(name: name, flags: [], properties: properties)
    }

    /// A reference entry that matches no base script.
    fileprivate var asLocal: AttachedScript {
        switch attachment {
        case .inheritedRemoved: self
        case .bare: AttachedScript(name: name, flags: [], properties: [])
        case .local, .inheritedChanged, .inheritedUnchanged: settingOwnProperties
        }
    }

    fileprivate func over(_ base: AttachedScript) -> AttachedScript {
        switch attachment {
        case .inheritedChanged:
            let names = Set(properties.map { $0.name.lowercased() })
            let kept = base.properties.filter { !names.contains($0.name.lowercased()) }
            return AttachedScript(
                name: name, flags: flags, properties: kept + settingOwnProperties.properties
            )
        case .local, .inheritedUnchanged, .inheritedRemoved, .bare:
            return asLocal
        }
    }

    /// The game never sets a property the record owns with flags 3 (edited and removed).
    private var settingOwnProperties: AttachedScript {
        AttachedScript(
            name: name, flags: flags,
            properties: properties.filter { !$0.flags.contains(.removed) }
        )
    }
}

nonisolated extension ScriptData {
    /// Placed base types with `VMAD` that `ModelBase` does not read (xEdit `wbDefinitionsTES5`).
    public static let otherScriptedBaseTypes: Set<FourCC> = ["ARMO", "LIGH"]
}

nonisolated extension RecordFields {
    /// The `VMAD` scripts of a base record of any type, through its own decoder where it
    /// has one. An `EXPL` is left out: the game never attaches its scripts.
    public static func scripts(of record: ESMRecord) throws -> [AttachedScript] {
        switch record.type {
        case "ARMO":
            return try Armor(record: record, localized: false).details.scriptData.scripts
        case "LIGH":
            return try LightRecord(record: record).details.scriptData.scripts
        case "EXPL":
            return []
        default:
            var fields = try RecordFields(record: record, type: record.type)
            return fields.scriptData().scripts
        }
    }
}
