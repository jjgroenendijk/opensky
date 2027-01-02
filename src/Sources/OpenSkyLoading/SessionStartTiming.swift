// The phases between the end of the world data load and the first drawn frame.
// The World readout lists them after the load stages; Instruments shows them as signposts.

public import Foundation
import OpenSkyFormatsCore
public import OpenSkyWorldInterface
import OSLog

/// Times the session start on the main actor and marks each phase as a signpost.
public final class SessionStartRecorder {
    private static let signposter = OSSignposter(
        subsystem: "nl.jjgroenendijk.opensky", category: "SessionStart"
    )
    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky", category: "SessionStart"
    )

    public private(set) var timing = SessionStartTiming()
    /// Each launcher step as it starts and ends, so the launcher can list the session start.
    public var report: ((WorldLoadEvent) -> Void)?
    private var firstFrameWait: (start: Stopwatch, state: OSSignpostIntervalState)?
    /// The wall clock the start and first-frame marks read.
    private let wallClock: () -> Date

    public init(wallClock: @escaping () -> Date) {
        self.wallClock = wallClock
    }

    public func measure<Result>(
        _ phase: SessionStartPhase,
        _ body: () throws -> Result
    ) rethrows -> Result {
        let state = Self.signposter.beginInterval("phase", "\(phase.rawValue, privacy: .public)")
        timing.startedAt = timing.startedAt ?? wallClock()
        let stage = phase.launcherStage
        if let stage {
            report?(WorldLoadEvent(stage: stage, kind: .started))
        }
        let start = Stopwatch()
        defer {
            let elapsed = start.elapsed
            timing.record(phase, elapsed)
            Self.signposter.endInterval("phase", state)
            if let stage {
                report?(WorldLoadEvent(stage: stage, kind: .finished(elapsed)))
            }
        }
        return try body()
    }

    /// Whether the game started and drew no frame yet.
    public var awaitsFirstFrame: Bool {
        firstFrameWait != nil
    }

    /// Starts the first-frame phase; `frameDidDraw()` ends it.
    public func waitForFirstFrame() {
        let state = Self.signposter.beginInterval(
            "phase", "\(SessionStartPhase.firstFrame.rawValue, privacy: .public)"
        )
        firstFrameWait = (Stopwatch(), state)
    }

    /// Ends the first-frame phase once and logs the whole session start.
    public func frameDidDraw() {
        guard let wait = firstFrameWait else { return }
        firstFrameWait = nil
        timing.record(.firstFrame, wait.start.elapsed)
        timing.firstFrameAt = wallClock()
        Self.signposter.endInterval("phase", wait.state)
        let phases = timing.measured.map { "\($0.phase.title) \($0.duration.secondsText)" }
        let summary = "\(timing.total.secondsText): " + phases.joined(separator: ", ")
        Self.logger.notice("[INFO] session start \(summary, privacy: .public)")
    }
}

nonisolated extension SessionStartPhase {
    /// The launcher's step for this phase. The first frame draws in the game window, after
    /// the launcher has closed.
    var launcherStage: WorldLoadStage? {
        switch self {
        case .renderer: .renderer
        case .systems: .gameSystems
        case .firstFrame: nil
        }
    }
}
