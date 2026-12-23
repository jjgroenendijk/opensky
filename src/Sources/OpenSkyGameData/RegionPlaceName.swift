// The name of a place in an exterior world, from the regions' map names (`REGN` `RDMP`).
// The order of the sources: docs/skyrim/formats/weather.md#regn.

public import OpenSkyFormatsESM
import simd

nonisolated public enum RegionPlaceName {
    /// The last answer; the game's `sDefaultCellName` holds it.
    public static let wilderness = "Wilderness"

    /// One region's map name, with its map area's priority and override flag.
    public struct Candidate: Equatable, Sendable {
        public let name: String
        public let priority: Int
        public let isOverride: Bool

        public init(name: String, priority: Int, isOverride: Bool = false) {
            self.name = name
            self.priority = priority
            self.isOverride = isOverride
        }
    }

    /// Where the place is. A loaded cell answers with its regions, else its own name;
    /// otherwise the regions whose areas hold the point answer.
    public enum Source: Equatable, Sendable {
        case loadedCell(regions: [Candidate], name: String?)
        case point(regions: [Candidate])
    }

    public static func name(
        of source: Source, worldName: String?, wilderness: String = Self.wilderness
    ) -> String {
        let found: String? = switch source {
        case let .loadedCell(regions, name): loadedCellName(regions: regions, name: name)
        case let .point(regions): best(regions)
        }
        return found ?? nonEmpty(worldName) ?? wilderness
    }

    /// The map name of a loaded cell's regions, else its own name.
    public static func loadedCellName(regions: [Candidate], name: String?) -> String? {
        best(regions) ?? nonEmpty(name)
    }

    /// An override beats a region without one; then the higher priority wins.
    static func best(_ candidates: [Candidate]) -> String? {
        candidates.filter { !$0.name.isEmpty }.max {
            ($0.isOverride ? 1 : 0, $0.priority) < ($1.isOverride ? 1 : 0, $1.priority)
        }?.name
    }

    private static func nonEmpty(_ text: String?) -> String? {
        text.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// The `REGN` records of a load order, for the place names they give.
nonisolated public struct RegionMapNames: Sendable {
    private let regions: [UInt32: Region]

    public init(regions: [UInt32: Region]) {
        self.regions = regions
    }

    /// The map names of these regions; a region without a map name is left out.
    public func candidates(
        _ regionIDs: [FormID], text: (LString) -> String?
    ) -> [RegionPlaceName.Candidate] {
        regionIDs.compactMap { regions[$0.rawValue] }.compactMap { region in
            guard let label = region.mapName, let name = text(label) else { return nil }
            return RegionPlaceName.Candidate(
                name: name, priority: region.mapPriority ?? 0, isOverride: region.mapOverride
            )
        }
    }

    /// The regions of this worldspace with a map name whose areas hold the point.
    public func regions(at point: SIMD2<Float>, worldspace: FormID) -> [FormID] {
        regions.values
            .filter { region in
                region.worldspace == worldspace && region.mapName != nil
                    && region.areas.contains { Self.holds($0.points, point) }
            }
            .map(\.formID)
            .sorted { $0.rawValue < $1.rawValue }
    }

    /// Even-odd test: a point on a ray that crosses the outline an odd number of times.
    public static func holds(_ outline: [SIMD2<Float>], _ point: SIMD2<Float>) -> Bool {
        guard outline.count >= 3 else { return false }
        var inside = false
        var previous = outline[outline.count - 1]
        for corner in outline {
            if (corner.y > point.y) != (previous.y > point.y) {
                let crossX = corner.x + (point.y - corner.y) / (previous.y - corner.y)
                    * (previous.x - corner.x)
                if point.x < crossX {
                    inside.toggle()
                }
            }
            previous = corner
        }
        return inside
    }
}

nonisolated extension WeatherStore {
    private var mapNames: RegionMapNames {
        RegionMapNames(regions: regions)
    }

    public func mapCandidates(
        _ regionIDs: [FormID], text: (LString) -> String?
    ) -> [RegionPlaceName.Candidate] {
        mapNames.candidates(regionIDs, text: text)
    }

    public func mapRegions(at point: SIMD2<Float>, worldspace: FormID) -> [FormID] {
        mapNames.regions(at: point, worldspace: worldspace)
    }
}
