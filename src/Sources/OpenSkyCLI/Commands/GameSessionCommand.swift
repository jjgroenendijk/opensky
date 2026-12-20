// `openskycli game launch` and `game run`: the two game commands that span
// more than one request.

import Foundation
import OpenSkyAgentControl
import OpenSkyCLIArguments

/// What `GameLaunch.start` opens.
struct GameLaunchPlan {
    let app: URL
    let title: Bool
    let hidden: Bool
    let survivalMode: String
    let dataRoot: String?
}

enum GameLaunch {
    static let retrySeconds = 0.5

    static func run(arguments: GameArguments.Launch) throws {
        let options = GameCommandOptions(arguments.game)
        let plan = try GameLaunchPlan(
            app: locateApp(arguments.app), title: arguments.title, hidden: arguments.hidden,
            survivalMode: arguments.survivalMode.rawValue, dataRoot: arguments.global.dataRoot
        )
        let status = try start(plan, options: options, wait: arguments.wait)
        print(GameCommand.output(status, options: options))
    }

    /// Opens the app unless one already serves the socket, and waits for it to be ready.
    /// One that is closing after `game quit` is waited out, then a new one starts.
    static func start(
        _ plan: GameLaunchPlan, options: GameCommandOptions, wait: Double
    ) throws -> AgentJSON {
        try waitForQuittingApp(options, seconds: wait)
        if (try? AgentClientSession(path: options.socketPath, connectTimeout: 2)) == nil {
            try open(plan, socket: options.socketPath)
        }
        return try waitForWorld(options, seconds: wait, onTitle: plan.title)
    }

    /// `--app`, then the app this binary is installed in, then the app built beside it,
    /// then `/Applications`.
    static func locateApp(_ path: String?) throws -> URL {
        if let path {
            return URL(filePath: path)
        }
        let binary = URL(filePath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let bundle = binary.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        if bundle.pathExtension == "app" {
            return bundle
        }
        let sibling = binary.deletingLastPathComponent().appending(path: "OpenSky.app")
        if FileManager.default.fileExists(atPath: sibling.path(percentEncoded: false)) {
            return sibling
        }
        let installed = URL(filePath: "/Applications/OpenSky.app")
        guard FileManager.default.fileExists(atPath: installed.path(percentEncoded: false)) else {
            throw CLIError.failure("no OpenSky.app found; build it or pass --app")
        }
        return installed
    }

    private static func open(_ plan: GameLaunchPlan, socket: String) throws {
        // -g keeps a hidden app in the background, so the app in front keeps the focus.
        var arguments = plan.hidden ? ["-g"] : []
        arguments += [
            "-n", plan.app.path(percentEncoded: false),
            "--env", "OPENSKY_AGENT_CONTROL=1",
            "--env", "OPENSKY_SKIP_LAUNCHER=1",
            "--env", "OPENSKY_START_AT_TITLE=\(plan.title ? 1 : 0)",
            "--env", "OPENSKY_SURVIVAL_MODE=\(plan.survivalMode)",
            "--env", "OPENSKY_AGENT_SOCKET=\(socket)",
            "--env", "OPENSKY_HIDDEN_WINDOW=\(plan.hidden ? 1 : 0)"
        ]
        if let dataRoot = plan.dataRoot {
            arguments += ["--env", "OPENSKY_DATA_ROOT=\(dataRoot)"]
        }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/open")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CLIError.failure("open failed with status \(process.terminationStatus)")
        }
    }

    /// Waits while the app on the socket answers that it is quitting.
    private static func waitForQuittingApp(
        _ options: GameCommandOptions, seconds: Double
    ) throws {
        let deadline = Date().addingTimeInterval(seconds)
        while isQuitting(options) {
            guard Date() < deadline else {
                throw CLIError.failure("timeout: the old app did not quit within \(Int(seconds)) s")
            }
            Thread.sleep(forTimeInterval: retrySeconds)
        }
    }

    private static func isQuitting(_ options: GameCommandOptions) -> Bool {
        guard
            let session = try? AgentClientSession(path: options.socketPath, connectTimeout: 2),
            let reply = try? session.call("status", timeout: 10)
        else { return false }
        return reply.result?["quitting"]?.boolValue == true
    }

    /// Retries the connection until the app reports a loaded world, or the main
    /// menu for `onTitle`, because the main menu loads no world.
    private static func waitForWorld(
        _ options: GameCommandOptions,
        seconds: Double,
        onTitle: Bool
    ) throws -> AgentJSON {
        let readyKey = onTitle ? "titleMenuOpen" : "worldReady"
        let deadline = Date().addingTimeInterval(seconds)
        var lastStatus: AgentJSON?
        while Date() < deadline {
            if
                let session = try? AgentClientSession(path: options.socketPath, connectTimeout: 2),
                let reply = try? session.call("status", timeout: 10),
                let result = reply.result
            {
                lastStatus = result
                if result[readyKey]?.boolValue == true {
                    return result
                }
            }
            Thread.sleep(forTimeInterval: retrySeconds)
        }
        let state = lastStatus == nil
            ? "the app never answered" : "the world did not finish loading"
        throw CLIError.failure("timeout: \(state) within \(Int(seconds)) s")
    }
}

enum GameScriptRun {
    static func run(arguments: GameArguments.Run) throws {
        let options = GameCommandOptions(arguments.game)
        let path = arguments.script
        let text = try String(contentsOf: URL(filePath: path), encoding: .utf8)
        let steps: [AgentScriptStep]
        do {
            steps = try AgentScript.parse(text)
        } catch {
            throw CLIError.failure(error.message)
        }
        let session = try GameCommand.connect(options)
        for step in steps {
            try runStep(step, session: session, options: options)
        }
        print(GameCommand.output(["ok": true, "steps": .init(steps.count)], options: options))
    }

    /// Runs the step, then its `until` check, until the check passes or the step has
    /// run `times` times.
    private static func runStep(
        _ step: AgentScriptStep,
        session: AgentClientSession,
        options: GameCommandOptions
    ) throws {
        let link = ScriptLink(session: session, options: options, line: step.lineNumber)
        guard let until = step.until else {
            try send(step.request, expect: step.expect, over: link)
            return
        }
        var misses: [String] = []
        for _ in 0 ..< until.times {
            try send(step.request, expect: step.expect, over: link)
            let reply = try send(until.request, expect: [:], over: link)
            misses = AgentScript.mismatches(of: reply.result, against: until.expect)
            if misses.isEmpty {
                return
            }
        }
        let missed = misses.joined(separator: "; ")
        throw CLIError.failure("line \(step.lineNumber): after \(until.times) runs, \(missed)")
    }

    /// Where a script's requests go, and the script line they come from.
    private struct ScriptLink {
        let session: AgentClientSession
        let options: GameCommandOptions
        let line: Int
    }

    /// Prints the reply. Stops the run at a failed reply or a missed expectation.
    @discardableResult
    private static func send(
        _ scripted: AgentRequest,
        expect: [String: AgentJSON],
        over link: ScriptLink
    ) throws -> AgentReply {
        let (session, options, line) = (link.session, link.options, link.line)
        var request = scripted
        try GameOutputPath.resolve(&request)
        let reply: AgentReply
        do {
            reply = try session.call(
                request.command, args: request.args,
                timeout: GameCommand.timeout(for: request, options: options)
            ) { event in
                print(GameCommand.output(event, options: options))
            }
        } catch {
            throw CLIError.failure("line \(line): \(error.code.rawValue): \(error.message)")
        }
        print(GameCommand.output(reply, options: options))
        unsafe fflush(stdout)
        if let error = reply.error {
            throw CLIError.failure("line \(line): \(error.code.rawValue): \(error.message)")
        }
        let misses = AgentScript.mismatches(of: reply.result, against: expect)
        guard misses.isEmpty else {
            throw CLIError.failure("line \(line): \(misses.joined(separator: "; "))")
        }
        return reply
    }
}
