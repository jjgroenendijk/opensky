// Starts and stops a frame profile recording of the running game, and reads its state
// (docs/opensky/tools/frame-profiler.md). The settings page and `game debug profile` both use it.

public import Foundation
public import OpenSkyAgentControl
import OpenSkyDiagnostics
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What a recording reads from the session each frame.
public typealias AgentFrameProfileHost = AgentMenuReadoutHost & AgentPlayerReadoutHost

public struct AgentFrameProfileAdapter {
    let hub: AgentHub
    let game: any AgentFrameProfileHost

    public init(hub: AgentHub) {
        self.hub = hub
        game = hub.hosts
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// `debug profile on|off`.
    func perform(on: Bool, out: String?) throws(AgentFailure) -> AgentJSON {
        guard on else { return stop() }
        return try start(url: out.map { URL(filePath: $0) }, appVersion: Self.appVersion)
    }

    /// The folder a recording goes in when the caller names none.
    public static func defaultFolder(now: Date) throws -> URL {
        let stamp = now.formatted(
            .iso8601.year().month().day().time(includingFractionalSeconds: false)
                .timeSeparator(.omitted).dateSeparator(.omitted)
        )
        return try recordingsFolder().appending(path: stamp, directoryHint: .isDirectory)
    }

    /// Where the app records when no `out` file is given, one folder per recording.
    public static func recordingsFolder() throws -> URL {
        try FileManager.default
            .url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Logs/OpenSky/frame-profile", directoryHint: .isDirectory)
    }

    /// Starts a recording into a new SQLite file at `url`, or in the default folder.
    public func start(url: URL?, appVersion: String) throws(AgentFailure) -> AgentJSON {
        guard let renderer = game.gameSession?.renderer else { throw hub.notReady() }
        let file: URL
        do {
            file = try url ?? Self.defaultFolder(now: hub.now())
                .appending(path: "profile.sqlite")
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
        } catch {
            throw AgentFailure(.invalidArgument, "cannot make the recording folder: \(error)")
        }
        let writer: FrameProfileWriter
        do {
            writer = try FrameProfileWriter(url: file, facts: [
                "started": hub.now().ISO8601Format(), "app": appVersion,
                "dataRoot": hub.dataRoot?.dataURL.path(percentEncoded: false) ?? ""
            ])
        } catch {
            throw AgentFailure(.invalidArgument, "cannot start the recording: \(error)")
        }
        renderer.profiler.context = FrameProfileContextReader(game: game).read
        renderer.startFrameProfile(writer)
        return state()
    }

    /// Stops the recording, once every frame is in the file.
    public func stop() -> AgentJSON {
        guard let renderer = game.gameSession?.renderer else { return state() }
        let path = renderer.profiler.recordingPath
        let frames = renderer.profiler.recordedFrames
        renderer.stopFrameProfile()
        renderer.profiler.context = nil
        return ["recording": false, "path": .init(path), "frames": .init(frames)]
    }

    public func state() -> AgentJSON {
        guard let profiler = game.gameSession?.renderer.profiler else {
            return ["recording": false]
        }
        return [
            "recording": .bool(profiler.isRecording),
            "path": .init(profiler.recordingPath),
            "frames": .init(profiler.recordedFrames),
            "stages": .init(profiler.stageCount)
        ]
    }
}

/// Reads the game context of a frame. The main quest is looked up twice a second,
/// because its stage changes rarely and the lookup walks every running quest.
final class FrameProfileContextReader {
    static let questInterval = 30
    /// A quest the journal shows ranks above any stage number, which fits in 16 bits.
    private static let shownRank = Int(UInt16.max) + 1

    private weak var game: (any AgentFrameProfileHost)?
    private var framesUntilQuest = 0
    private var quest: (editorID: String?, stage: Int?) = (nil, nil)

    init(game: any AgentFrameProfileHost) {
        self.game = game
    }

    func read() -> FrameProfileContext {
        guard let game, let session = game.gameSession else { return FrameProfileContext() }
        let position = session.freeFlyCamera.position
        let streamer = game.streamer
        var context = FrameProfileContext(
            gameDays: Double(session.gameTime.clock.daysPassed),
            worldspace: streamer.worldspaceEditorID,
            position: position
        )
        if let interior = streamer.interiorScene {
            context.worldspace = nil
            context.cell = interior.summary.cellName
        } else {
            let grid = CellCoordinate(containing: position)
            context.cell = "\(grid.x),\(grid.y)"
        }
        if framesUntilQuest <= 0 {
            quest = Self.mainQuest(game.journalMenu.questRuntime)
            framesUntilQuest = Self.questInterval
        }
        framesUntilQuest -= 1
        context.quest = quest.editorID
        context.questStage = quest.stage
        return context
    }

    /// The running main quest the journal shows, else the one with the highest stage.
    private static func mainQuest(_ quests: (any QuestRuntimePort)?) -> (String?, Int?) {
        guard let quests else { return (nil, nil) }
        var best: (rank: Int, editorID: String)?
        for (quest, _) in quests.runningQuests() where quest.kind == .mainQuest {
            guard
                let state = attempt({ try quests.state(of: quest.formID) }), !state.isCompleted,
                let stage = state.stagesReached.last
            else { continue }
            let rank = (state.journalLog != nil ? shownRank : 0) + Int(stage)
            if rank > best?.rank ?? -1 {
                best = (rank, quest.editorID ?? "")
            }
        }
        return (best?.editorID, best.map { $0.rank % shownRank })
    }
}
