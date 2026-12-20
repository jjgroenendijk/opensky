// `profile record`: start a new game in the app, step a fixed number of frames with the
// frame profiler on, and save the last frame
// (docs/opensky/tools/frame-profiler.md#record-a-fixed-start).
// Stepped frames are 1/60 s of game time each, so two runs record the same moments.

import Foundation
import OpenSkyAgentControl
import OpenSkyCLIArguments

enum ProfileRecordCommand {
    private static let pollSeconds = 0.5
    /// Frames stepped between two looks while the new game loads and fades in.
    private static let arrivalStepFrames = 10
    /// How long the title menu gets to answer one accept press before the next.
    private static let titleRetrySeconds = 3.0

    static func run(arguments: ProfileArguments.Record) throws {
        let folder = try outputFolder(arguments.out)
        let options = GameCommandOptions(socket: arguments.socket)
        let cartRide = arguments.at == nil
        let plan = try GameLaunchPlan(
            app: GameLaunch.locateApp(arguments.app), title: cartRide, hidden: arguments.hidden,
            survivalMode: SurvivalModeAnswer.off.rawValue, dataRoot: arguments.global.dataRoot
        )
        _ = try GameLaunch.start(plan, options: options, wait: arguments.wait)
        let driver = try Driver(options: options)
        defer {
            if !arguments.keepOpen {
                _ = try? driver.call(["quit"])
            }
        }
        _ = try driver.call(["debug", "sound", "off"])
        if let set = arguments.set {
            _ = try driver.call(["debug", "setting", set])
        }
        if let start = arguments.at {
            _ = try driver.call(["debug", "newgame", "--at", start, "--no-racemenu"])
        }
        try waitForArrival(driver, cartRide: cartRide, seconds: arguments.wait)
        _ = try driver.call(["time", "pause"])
        if arguments.warmUp > 0 {
            _ = try driver.call(["time", "step", "\(arguments.warmUp)"], frames: arguments.warmUp)
        }
        let recording = folder.appending(path: "profile.sqlite").path(percentEncoded: false)
        _ = try driver.call(["debug", "profile", "on", "--out", recording])
        _ = try driver.call(["time", "step", "\(arguments.frames)"], frames: arguments.frames)
        let stopped = try driver.call(["debug", "profile", "off"])
        let screenshot = folder.appending(path: "frame.png").path(percentEncoded: false)
        // A paused window may present no frame in time; a second render still shows the view.
        do {
            _ = try driver.call(["screenshot", "--out", screenshot])
        } catch {
            _ = try driver.call(["screenshot", "--offscreen", "--out", screenshot])
        }
        print("recording: \(recording)")
        print("frames: \(stopped["frames"]?.intValue ?? 0)")
        print("screenshot: \(screenshot)")
    }

    /// `--out` must be a new folder, so a run never overwrites an older one.
    private static func outputFolder(_ out: String?) throws -> URL {
        guard let out else { return try RunDirectory.create("profile-record") }
        let url = URL(filePath: out, directoryHint: .isDirectory).standardizedFileURL
        guard !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            throw CLIError.failure("--out \(out) exists; name a new folder")
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Picks New on the title menu until the new game starts. From the load on, the game
    /// is paused and stepped a few frames at a time until the loading cover and the screen
    /// fade lift, so the world has run the same game time in every run.
    private static func waitForArrival(_ driver: Driver, cartRide: Bool, seconds: Double) throws {
        let deadline = Date().addingTimeInterval(seconds)
        var lastPress = Date.distantPast
        var paused = false
        while Date() < deadline {
            let menu = try driver.call(["state", "menu"])
            let frame = try driver.call(["state", "frame"])
            switch NewGameArrival(menu: menu, frame: frame, cartRide: cartRide) {
            case .arrived:
                return
            case .onTitle where Date().timeIntervalSince(lastPress) >= titleRetrySeconds:
                // Continue is the first row when a save exists, so New is picked by name.
                // The question that follows takes accept as its yes.
                if menu["titleState"]?.stringValue == "Main" {
                    _ = try driver.call(["input", "select", TitleMenuEntryLabel.new])
                }
                _ = try driver.call(["input", "press", "menuAccept"])
                lastPress = Date()
            case .onTitle:
                Thread.sleep(forTimeInterval: pollSeconds)
            case .loading:
                if !paused {
                    _ = try driver.call(["time", "pause"])
                    paused = true
                }
                _ = try driver.call(
                    ["time", "step", "\(arrivalStepFrames)"], frames: arrivalStepFrames
                )
            }
        }
        throw CLIError.failure("timeout: the new game did not arrive within \(Int(seconds)) s")
    }

    /// The title menu's New row, as `input select` names it.
    private enum TitleMenuEntryLabel {
        static let new = "New"
    }

    /// One socket session and the app's own command list.
    private struct Driver {
        let session: AgentClientSession
        let commands: AgentCommandList
        let options: GameCommandOptions

        init(options: GameCommandOptions) throws {
            session = try GameCommand.connect(options)
            commands = GameCommand.commandList(session)
            self.options = options
        }

        /// The reply's result; a failed reply ends the run. A frame step waits up to half a
        /// second per frame, for slow frames on a busy machine.
        func call(_ words: [String], frames: Int = 0) throws -> AgentJSON {
            var request: AgentRequest
            let reply: AgentReply
            do {
                request = try AgentCommandLine.request(words, commands: commands)
                try GameOutputPath.resolve(&request)
                let wait = GameCommand.timeout(for: request, options: options)
                    + Double(frames) * 0.5
                reply = try session.call(request.command, args: request.args, timeout: wait)
            } catch let failure as AgentFailure {
                throw CLIError.failure("\(words.joined(separator: " ")): \(failure.message)")
            }
            if let error = reply.error {
                throw CLIError.failure(
                    "\(words.joined(separator: " ")): \(error.code.rawValue): \(error.message)"
                )
            }
            return reply.result ?? .null
        }
    }
}
