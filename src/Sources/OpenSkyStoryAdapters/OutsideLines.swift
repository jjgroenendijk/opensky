// When the scripts of a line outside the menu run: the begin script as each part starts, and
// the end script once, as the last part ends or the line is cut
// (docs/skyrim/dialogue/response-scripts.md#outside-the-menu).

import OpenSkyAudio
import OpenSkyFormatsESM

/// A line that is said outside the menu.
nonisolated struct OutsideLine: Equatable {
    let info: FormID
    /// Who is heard.
    let speaker: ReferenceKey
    /// Whom the scripts get as the speaker. A `Say` of an object can name another one.
    let voice: ReferenceKey
    /// The seconds of each part when no voice sounds.
    var parts: [Float] = [0]
    /// The speaker stands in the loaded world, so its unload cuts the line.
    var hasBody = false
    var diesWithSpeaker = false
    fileprivate(set) var begun = 0
    /// Set while the line runs without a voice.
    fileprivate(set) var silence: Silence?

    /// The part said now, in scene seconds.
    struct Silence: Equatable {
        var start: Double
        var end: Double
    }

    init(info: FormID, speaker: ReferenceKey, voice: ReferenceKey, parts: [Float] = [0]) {
        self.info = info
        self.speaker = speaker
        self.voice = voice
        self.parts = parts
    }
}

/// The lines whose end script has not run, by the order they started in.
nonisolated struct OutsideLines {
    struct Run: Equatable {
        let phase: TopicInfoFragmentPhase
        let info: FormID
        let voice: ReferenceKey
    }

    private(set) var lines: [Int: OutsideLine] = [:]
    private var started = 0

    /// Follows a new line. An old line of the speaker is cut, or it plays on and its end
    /// script is lost.
    mutating func start(_ line: OutsideLine, overlaps: Bool) -> (id: Int, runs: [Run]) {
        var runs: [Run] = []
        for (id, old) in lines where old.speaker == line.speaker {
            if overlaps {
                lines[id] = nil
            } else {
                runs += note(.cut, of: id, now: 0)
            }
        }
        started += 1
        lines[started] = line
        return (started, runs)
    }

    /// `now` counts scene seconds. A line that is not followed any more runs nothing.
    mutating func note(_ event: SpokenLineEvent, of id: Int, now: Double) -> [Run] {
        guard let line = lines[id] else { return [] }
        switch event {
        case .partStarted:
            return [begin(id, line)]
        case .failed:
            return line.silence == nil ? [beginSilently(id, line, at: now, from: now)] : []
        case .cut:
            lines[id] = nil
            return line.begun > 0 ? [run(.end, of: line)] : []
        case .ended:
            lines[id] = nil
            return (line.begun > 0 ? [] : [run(.begin, of: line)]) + [run(.end, of: line)]
        }
    }

    /// Goes on with the lines that have no voice. A part ends in a later update than it
    /// started in.
    mutating func advance(to now: Double) -> [Run] {
        lines.keys.sorted().compactMap { id in
            guard
                let line = lines[id], let silence = line.silence,
                now > silence.start, now >= silence.end
            else { return nil }
            guard line.begun >= line.parts.count else {
                return beginSilently(id, line, at: now, from: silence.end)
            }
            lines[id] = nil
            return run(.end, of: line)
        }
    }

    private mutating func begin(_ id: Int, _ line: OutsideLine) -> Run {
        lines[id]?.begun += 1
        return run(.begin, of: line)
    }

    private mutating func beginSilently(
        _ id: Int, _ line: OutsideLine, at now: Double, from start: Double
    ) -> Run {
        let seconds = line.parts.indices.contains(line.begun) ? line.parts[line.begun] : 0
        lines[id]?.silence = OutsideLine.Silence(start: now, end: start + Double(seconds))
        return begin(id, line)
    }

    private func run(_ phase: TopicInfoFragmentPhase, of line: OutsideLine) -> Run {
        Run(phase: phase, info: line.info, voice: line.voice)
    }
}
