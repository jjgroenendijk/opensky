// When the player last left each cell, so a cell can reset on the next visit. The rule
// is the CK wiki "Cell Reset" page; see docs/skyrim/world/cell-reset.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Kept on the player: the game hour of the last departure from each cell and encounter zone.
nonisolated public struct CellResetLedger: WorldStateComponent, Hashable, Sendable {
    /// `GameClock.totalGameSeconds` / 3600 at the moment the cell stopped being resident. The
    /// key holds the FormID of the CELL record, of an exterior one too: `interior(cell)`.
    public var departures: [CellSceneLocation: Double]
    /// The hour the player left each encounter zone, by the key of its record.
    public var zoneDepartures: [ReferenceKey: Double]
    /// The hour of each zone's last reset. A cell of the zone resets when the player left the
    /// cell before it.
    public var zoneResets: [ReferenceKey: Double]

    public static var componentKind: WorldStateComponentKind {
        .cellReset
    }

    public init(
        departures: [CellSceneLocation: Double] = [:],
        zoneDepartures: [ReferenceKey: Double] = [:], zoneResets: [ReferenceKey: Double] = [:]
    ) {
        self.departures = departures
        self.zoneDepartures = zoneDepartures
        self.zoneResets = zoneResets
    }

    public var isEmpty: Bool {
        departures.isEmpty && zoneDepartures.isEmpty && zoneResets.isEmpty
    }

    /// The player comes into `zone` from outside it.
    public mutating func enter(
        _ zone: ReferenceKey, at now: Double, cleared: Bool, settings: CellResetSettings
    ) {
        guard let departure = zoneDepartures.removeValue(forKey: zone) else { return }
        if settings.isDue(departedAt: departure, now: now, cleared: cleared) {
            zoneResets[zone] = now
        }
    }

    /// Whether what the player left at `departure` in `zone` resets.
    public func isDue(departedAt departure: Double, in zone: ReferenceKey) -> Bool {
        zoneResets[zone].map { departure < $0 } ?? false
    }
}

nonisolated extension WorldStateComponentKind {
    public static let cellReset = Self(rawValue: "cellReset", order: 36, affectsCellBuild: false)
}

/// `iHoursToRespawnCell` and `iHoursToRespawnCellCleared`, in game hours.
nonisolated public struct CellResetSettings: Equatable, Sendable {
    /// The CK wiki defaults, which `Skyrim.esm` also sets.
    public var hours = 240
    public var clearedHours = 720

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("iHoursToRespawnCell", into: &settings, \.hours)
        store.read("iHoursToRespawnCellCleared", into: &settings, \.clearedHours)
        return settings
    }

    /// A dead actor outside the loaded area comes back after more than the set whole game
    /// hours; at once when no hour is known. See docs/skyrim/actors/timed-respawn.md#the-time.
    public func isRespawnDue(departedAt departure: Double?, now: Double, cleared: Bool) -> Bool {
        guard let departure else { return true }
        guard departure.isFinite, now.isFinite else { return false }
        let hours = now.rounded(.down) - departure.rounded(.down)
        return hours > Double(cleared ? clearedHours : self.hours)
    }

    /// A cell resets when the player comes back after more than the set game hours. A
    /// cleared location waits the longer interval.
    public func isDue(departedAt departure: Double, now: Double, cleared: Bool) -> Bool {
        guard departure.isFinite, now.isFinite else { return false }
        return now - departure > Double(cleared ? clearedHours : hours)
    }
}
