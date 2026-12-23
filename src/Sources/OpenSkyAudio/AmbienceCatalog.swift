// Per-cell ambient sound bed resolution, pure over the REGN/ASPC stores.
//   Exterior: CELL XCLR -> REGN -> type-7 RDAT sound area (RDSA: SNDR/SOUN)
//   Interior: CELL XCAS -> ASPC SNAM (SNDR), plus an optional borrowed RDAT region
// Sources: xEdit wbDefinitionsCommon.pas (REGN.RDSA), wbDefinitionsTES5.pas (ASPC).

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
import simd

/// Where the player entered a cell, which decides the regions of the cell that count.
nonisolated public struct AmbiencePlace: Equatable, Sendable {
    public let worldspace: FormID
    public let position: SIMD2<Float>

    public init(worldspace: FormID, position: SIMD2<Float>) {
        self.worldspace = worldspace
        self.position = position
    }
}

/// Identity of the cell whose ambience should be playing. The streamer emits a
/// fresh value whenever the center cell changes (exterior recenter, interior
/// enter/exit). Pure value, Sendable; the director owns no streaming state.
nonisolated public struct AmbienceContext: Equatable, Sendable {
    /// XCLR REGN FormIDs for exterior ambience; empty for interiors.
    public let regions: [FormID]
    /// XCAS acoustic-space FormID for interior ambience; nil for exteriors.
    public let acousticSpace: FormID?
    public let isInterior: Bool
    /// The placed acoustic space box that holds the player. It wins over the cell's own
    /// space, and outdoors its region replaces the cell's regions
    /// (docs/skyrim/formats/acoustic-space.md#placed-acoustic-spaces).
    public let placedSpace: FormID?
    /// Nil in a scene without a worldspace: every region of the list then counts.
    public let place: AmbiencePlace?

    static let empty = AmbienceContext(regions: [], acousticSpace: nil, isInterior: false)

    public init(
        regions: [FormID], acousticSpace: FormID?, isInterior: Bool, placedSpace: FormID? = nil,
        place: AmbiencePlace? = nil
    ) {
        self.regions = regions
        self.acousticSpace = acousticSpace
        self.isInterior = isInterior
        self.placedSpace = placedSpace
        self.place = place
    }

    /// The space whose ambience and reverb apply now.
    public var currentSpace: FormID? {
        placedSpace ?? acousticSpace
    }
}

/// The region sounds for the current context, in record order (REGN.RDSA, then
/// ASPC.SNAM before the ASPC.RDAT borrow), so the director's diff stays deterministic.
/// Which of them loop and which play now and then is the director's call.
nonisolated public struct AmbienceBed: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        /// SNDR descriptor or SOUN legacy marker. The director resolves the
        /// SOUN -> SNDR hop through SoundRecordStore before playback.
        public let sound: FormID
        /// The weather the entry plays in; empty plays in all weather.
        public var weather: Region.SoundConditions = []
        /// 1 or more is a loop; below 1 the entry is a one-shot that rolls at each check.
        public var chance: Float = 1

        public init(sound: FormID, weather: Region.SoundConditions = [], chance: Float = 1) {
            self.sound = sound
            self.weather = weather
            self.chance = chance
        }

        init(_ entry: Region.SoundEntry) {
            self.init(sound: entry.sound, weather: entry.conditions, chance: entry.chance)
        }

        /// No weather, such as indoors, lets every entry play.
        public func plays(in weather: Weather.Precipitation) -> Bool {
            switch weather {
            case .none: true
            case .pleasant: self.weather.isEmpty || self.weather.contains(.pleasant)
            case .cloudy: self.weather.isEmpty || self.weather.contains(.cloudy)
            case .rainy: self.weather.isEmpty || self.weather.contains(.rainy)
            case .snow: self.weather.isEmpty || self.weather.contains(.snowy)
            }
        }
    }

    public let entries: [Entry]

    public static let empty = AmbienceBed(entries: [])

    public static func resolve(
        context: AmbienceContext,
        weatherStore: WeatherStore?,
        aspcStore: AcousticSpaceStore?
    ) -> AmbienceBed {
        if context.isInterior || context.placedSpace != nil {
            return resolveInterior(
                acousticSpace: context.currentSpace,
                weatherStore: weatherStore,
                aspcStore: aspcStore
            )
        }
        return resolveExterior(
            regions: context.regions, place: context.place, weatherStore: weatherStore
        )
    }

    private static func resolveInterior(
        acousticSpace: FormID?,
        weatherStore: WeatherStore?,
        aspcStore: AcousticSpaceStore?
    ) -> AmbienceBed {
        guard let acousticSpace, let aspc = aspcStore?.acousticSpace(acousticSpace) else {
            return .empty
        }
        var entries: [Entry] = []
        if let direct = aspc.ambientSound {
            entries.append(Entry(sound: direct))
        }
        if
            let borrowed = aspc.borrowedRegion,
            let region = weatherStore?.region(borrowed)
        {
            entries.append(contentsOf: region.soundList.map(Entry.init))
        }
        return AmbienceBed(entries: entries)
    }

    /// The first region with the override flag replaces the entries before it. After it, only
    /// an override region with a higher priority replaces the list.
    private static func resolveExterior(
        regions: [FormID],
        place: AmbiencePlace?,
        weatherStore: WeatherStore?
    ) -> AmbienceBed {
        var chosen: [Region] = []
        var overridePriority: Int?
        for region in regions.compactMap({ weatherStore?.region($0) }) {
            if let place, !region.holds(place) {
                continue
            }
            let priority = region.soundPriority ?? 0
            if region.soundOverride {
                guard overridePriority.map({ priority > $0 }) ?? true else { continue }
                overridePriority = priority
                chosen = [region]
            } else if overridePriority == nil {
                chosen.append(region)
            }
        }
        return AmbienceBed(entries: chosen.flatMap { $0.soundList.map(Entry.init) })
    }
}

nonisolated extension Region {
    fileprivate func holds(_ place: AmbiencePlace) -> Bool {
        worldspace == place.worldspace
            && areas.contains { RegionMapNames.holds($0.points, place.position) }
    }
}
