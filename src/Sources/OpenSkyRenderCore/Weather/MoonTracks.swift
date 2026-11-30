// The moons' running state between sky updates: the angle along the path and the shown
// phase. The game keeps both outside the save (docs/engine/celestial-sky.md#moons).

public import OpenSkyFormatsESM

/// One moon's angle and phase. A new moon starts at the top of its path, at hour 0.
nonisolated public struct MoonTrack: Equatable, Sendable {
    /// The mask that hides the stars behind the moon fades in this much below the moon.
    static let maskLeadDegrees: Float = 0.5

    /// Degrees along the path from where the moon rises, 0 up to 360.
    public private(set) var pathDegrees: Float = 90
    public private(set) var phase = MoonPhase.full
    private var lastHour: Float = 0
    private var pendingPhase: MoonPhase?
    private var checkedDay: Int?

    public init() {}

    /// Only the hour of day counts: a whole skipped day adds nothing, and a step back in
    /// time counts as a step forward.
    mutating func advance(hour: Float, speed: Float) {
        guard hour.isFinite, speed.isFinite else { return }
        var delta = hour - lastHour
        if delta < 0 {
            delta += 24
        }
        lastHour = hour
        let degrees = (pathDegrees + speed * 60 * delta).truncatingRemainder(dividingBy: 360)
        pathDegrees = degrees < 0 ? degrees + 360 : degrees
    }

    /// Looks for a new phase once per game day, and shows it when the moon and its mask
    /// are hidden. A load or the way out of an interior shows only a phase it finds new at
    /// once; a phase already waiting keeps waiting, as in the reference game.
    mutating func updatePhase(
        day: Int, phaseLengthDays: Int, tuning: MoonSettings, sky: (atOnce: Bool, starsHidden: Bool)
    ) {
        let first = checkedDay == nil
        if first || sky.atOnce || day > (checkedDay ?? day) {
            checkedDay = day
            let index = MoonPhase.at(daysPassed: Float(day), phaseLengthDays: phaseLengthDays)
            if first || (sky.atOnce && index != (pendingPhase ?? phase)) {
                phase = index
                pendingPhase = nil
            } else if index != (pendingPhase ?? phase) {
                pendingPhase = index == phase ? nil : index
            }
        }
        if let pending = pendingPhase, isHidden(tuning: tuning, starsHidden: sky.starsHidden) {
            phase = pending
            pendingPhase = nil
        }
    }

    func isHidden(tuning: MoonSettings, starsHidden: Bool) -> Bool {
        let low = tuning.fadeEnd
        guard pathDegrees <= low || pathDegrees >= 180 - low else { return false }
        let mask = low - Self.maskLeadDegrees
        return starsHidden || pathDegrees <= mask || pathDegrees >= 180 - mask
    }
}

/// The tracks of the moons the climate shows. A moon the climate drops loses its track,
/// and starts again when a climate shows it.
nonisolated public struct MoonTracks: Equatable, Sendable {
    private var tracks: [Moon: MoonTrack] = [:]
    /// The next update shows a new phase at once: after a load, and when the sky comes
    /// back from an interior.
    public var swapsAtOnce = true

    public init() {}

    public func track(_ moon: Moon) -> MoonTrack? {
        tracks[moon]
    }

    public mutating func advance(
        to time: (hour: Float, daysPassed: Float),
        climate: Climate?,
        settings: SkySettings,
        starsHidden: Bool
    ) {
        guard let timing = climate?.timing, time.daysPassed.isFinite else {
            tracks = [:]
            return
        }
        let day = Int(time.daysPassed.rounded(.down))
        for moon in [Moon.masser, .secunda] {
            let isMasser = moon == .masser
            let tuning = isMasser ? settings.masser : settings.secunda
            guard isMasser ? timing.masser : timing.secunda else {
                tracks[moon] = nil
                continue
            }
            var track = tracks[moon] ?? MoonTrack()
            track.advance(hour: CelestialSky.wrapHour(time.hour), speed: tuning.speed)
            track.updatePhase(
                day: day, phaseLengthDays: timing.phaseLengthDays, tuning: tuning,
                sky: (swapsAtOnce, starsHidden)
            )
            tracks[moon] = track
        }
        swapsAtOnce = false
    }
}
