// The lips of a dragon, a hagraven, or a riekling: its lip grid sets number variables of
// its behaviour graph. Rules: docs/skyrim/formats/lip.md#creature-slots.

import OpenSkyFormatsAnimation
import OpenSkyFormatsESM

/// One line's creature grid with the graph variable each slot sets.
nonisolated struct CreatureLipTrack: Equatable {
    let track: LIPFile
    /// The race's target names, in slot order.
    let variables: [String]

    /// Nil for a humanoid grid, and for a race that names no targets.
    init?(track: LIPFile, variables: [String]) {
        guard track.header.slotsPerFrame == LIPFile.creatureSlotsPerFrame, !variables.isEmpty
        else { return nil }
        self.track = track
        self.variables = variables
    }

    /// The variable values `seconds` after the line started.
    func values(at seconds: Double) -> [String: Float] {
        let row = track.frame(atTrackTime: seconds)
        return values { row.value(at: $0) }
    }

    var atRest: [String: Float] {
        values { _ in 0 }
    }

    private func values(_ value: (Int) -> Float) -> [String: Float] {
        let slots = variables.prefix(LIPFile.creatureSlotsPerFrame).enumerated()
        return Dictionary(slots.map { ($1, value($0)) }) { first, _ in first }
    }
}

extension AudioCoordinator {
    /// Puts a creature's track on `speaker`. False when the grid or the race has none.
    func startCreatureLips(_ speaker: ReferenceKey, track: LIPFile) -> Bool {
        let variables = world?.lipVariableNames(of: speaker) ?? []
        guard let lips = CreatureLipTrack(track: track, variables: variables) else { return false }
        speech.channels[speaker]?.creatureLips = lips
        world?.setLipVariables(lips.values(at: 0), of: speaker)
        return true
    }

    /// Shows this frame's row of the grid.
    func advanceCreatureLips(_ speaker: ReferenceKey, now: Float) {
        guard
            let channel = speech.channels[speaker], let lips = channel.creatureLips,
            let start = channel.lipStart
        else { return }
        world?.setLipVariables(lips.values(at: Double(now - start)), of: speaker)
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
