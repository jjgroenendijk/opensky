// The lips of a dragon, a hagraven, or a riekling: its lip grid sets number variables of
// its behaviour graph. Rules: docs/skyrim/formats/lip.md#creature-slots.

import OpenSkyFormatsAnimation
import OpenSkyFormatsESM

/// One line's creature grid with the graph variable each slot sets.
nonisolated struct CreatureLipTrack: Equatable {
    let track: LIPFile
    /// The race's target names, in slot order.
    let variables: [String]
    /// The animation time the line started at. The mouth runs on this clock alone, not on
    /// the place in the sound.
    let start: Float

    /// A race may name more variables than this; those stay at 0.
    static let slotsPerRow = 16

    /// Nil for a race that names no targets.
    init?(track: LIPFile, variables: [String], start: Float) {
        guard !variables.isEmpty else { return nil }
        self.track = track
        self.variables = variables
        self.start = start
    }

    /// The variable values at animation time `now`: the row of that thirtieth of a second,
    /// and 0 before the first row and after the last.
    func values(at now: Float) -> [String: Float] {
        let seconds = Double(now - start)
        guard seconds >= 0, seconds * LIPFile.framesPerSecond < Double(track.header.frameCount)
        else { return atRest }
        let row = track.frame(atTrackTime: seconds)
        let slots = min(track.header.slotsPerFrame, Self.slotsPerRow)
        return values { $0 < slots ? row.value(at: $0) : 0 }
    }

    var atRest: [String: Float] {
        values { _ in 0 }
    }

    private func values(_ value: (Int) -> Float) -> [String: Float] {
        Dictionary(variables.enumerated().map { ($1, value($0)) }) { first, _ in first }
    }
}

extension AudioCoordinator {
    /// Puts a creature's track on `speaker`. False when the race names no
    /// variables.
    func startCreatureLips(_ speaker: ReferenceKey, track: LIPFile) -> Bool {
        let variables = world?.lipVariableNames(of: speaker) ?? []
        let now = world?.audioAnimationTime ?? 0
        guard let lips = CreatureLipTrack(track: track, variables: variables, start: now)
        else { return false }
        speech.channels[speaker]?.creatureLips = lips
        world?.setLipVariables(lips.values(at: now), of: speaker)
        return true
    }

    /// Shows this frame's row of the grid.
    func advanceCreatureLips(_ speaker: ReferenceKey, now: Float) {
        guard let lips = speech.channels[speaker]?.creatureLips else { return }
        world?.setLipVariables(lips.values(at: now), of: speaker)
    }

    /// Puts every lip variable of `speaker` back to 0, as a line's end does.
    func restCreatureLips(_ speaker: ReferenceKey) {
        guard let lips = speech.channels[speaker]?.creatureLips else { return }
        speech.channels[speaker]?.creatureLips = nil
        world?.setLipVariables(lips.atRest, of: speaker)
    }

    /// Ends `speaker`'s line and returns its channel, with a creature's lips at rest.
    func removeChannel(of speaker: ReferenceKey) -> SpeechChannel? {
        restCreatureLips(speaker)
        return speech.channels.removeValue(forKey: speaker)
    }
}
