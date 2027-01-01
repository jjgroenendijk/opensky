// The records the race menu offers choices from: the playable head parts, the form
// lists that name their races, and the colours. See docs/skyrim/ui/race-menu.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public struct ChargenRecords: Sendable {
    /// HDPT records with the playable flag, in load order.
    public let headParts: [HeadPart]
    /// Every HDPT record, because an extra part is not playable itself.
    private let partsByID: [UInt32: HeadPart]
    public let formLists: [UInt32: FormList]
    public let colors: [UInt32: ColorForm]

    /// Every plugin's records; a later plugin's override wins.
    public init(loadOrder: LoadOrderPlugins, skipped: inout SkippedRecords) {
        let parts = loadOrder.indexRecords(of: "HDPT", skipped: &skipped) {
            try HeadPart(record: $0, localized: $1)
        }
        partsByID = parts
        headParts = parts.keys.sorted().compactMap { parts[$0] }
            .filter { $0.flags.contains(.playable) }
        formLists = loadOrder.indexRecords(of: "FLST", skipped: &skipped) {
            try FormList(record: $0)
        }
        colors = loadOrder.indexRecords(of: "CLFM", skipped: &skipped) {
            try ColorForm(record: $0, localized: $1)
        }
    }

    /// The parts of `type` the race menu lists for a race and sex.
    public func parts(_ type: HeadPart.PartType, race: FormID, isFemale: Bool) -> [HeadPart] {
        parts(race: race, isFemale: isFemale).filter { $0.partType == type }
    }

    private func parts(race: FormID, isFemale: Bool) -> [HeadPart] {
        headParts.filter { part in
            part.isListedInRaceMenu(
                race: race, isFemale: isFemale,
                raceList: part.validRaces.flatMap { formLists[$0.rawValue] }
            )
        }
    }

    /// The models and the face-shape files of every listed part and its extra parts, which
    /// `Game.PrecacheCharGen` loads (docs/skyrim/scripting/papyrus-spell-natives.md#preload).
    public func meshPaths(race: FormID, isFemale: Bool) -> [String] {
        var seen: Set<UInt32> = []
        var waiting = parts(race: race, isFemale: isFemale)
        var paths: [String] = []
        while let part = waiting.popLast() {
            guard seen.insert(part.formID.rawValue).inserted else { continue }
            paths += [part.model?.path].compactMap(\.self) + part.morphPaths.map(\.path)
            waiting += part.extraParts.compactMap { partsByID[$0.rawValue] }
        }
        return Set(paths).sorted()
    }
}
