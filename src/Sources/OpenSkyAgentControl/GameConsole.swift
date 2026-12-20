// The developer console: typed lines, their output, and the command history. A line
// runs a game command through the same router as the control socket, a classic console
// command translated to one, or the bundled `openskycli`. The app's console window and
// `openskycli game console` both drive it. See docs/opensky/tools/game-console.md.

import Foundation

/// One line of console output.
nonisolated public struct ConsoleEntry: Equatable, Sendable {
    nonisolated public enum Kind: String, Sendable {
        /// The typed line, echoed.
        case input
        case output
        case error
        case info
    }

    public let id: Int
    public let kind: Kind
    public let text: String
}

/// What one submitted line printed, for `console run`.
nonisolated public struct ConsoleLineResult: Equatable, Sendable {
    public var lines: [String] = []
    public var ok = true
}

@MainActor
public final class GameConsole: AgentConsole {
    public static let entryLimit = 2000
    public static let historyLimit = 200

    public private(set) var entries: [ConsoleEntry] = []
    /// Submitted lines, oldest first.
    public private(set) var history: [String] = []
    public private(set) var isShown = false
    /// Called after the entries change, so a window can redraw.
    public var onChange: (() -> Void)?
    /// Called when `show` or `hide` changes `isShown`.
    public var onShownChange: ((Bool) -> Void)?
    /// Starts `openskycli`; nil leaves CLI lines refused.
    public var cli: (any ConsoleCLIRunning)?
    public let commands: AgentCommandList

    private enum Job {
        case game(AgentWait)
        case cli(any ConsoleCLIJob)
    }

    private struct Running {
        let lineID: Int
        let job: Job
        var result: ConsoleLineResult
    }

    private let router: AgentCommandRouter
    private var queue: [(id: Int, line: String)] = []
    private var running: Running?
    private var finished: [Int: ConsoleLineResult] = [:]
    private var nextEntryID = 1
    private var nextLineID = 1

    public init(router: AgentCommandRouter, commands: AgentCommandList = .builtIn) {
        self.router = router
        self.commands = commands
    }

    public var isBusy: Bool {
        running != nil || !queue.isEmpty
    }

    public func show() {
        setShown(true)
    }

    public func hide() {
        setShown(false)
    }

    public func toggle() {
        setShown(!isShown)
    }

    private func setShown(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        onShownChange?(shown)
    }

    /// Queues a line and starts it when nothing runs. Returns the line's id for `result`.
    @discardableResult
    public func submit(_ line: String, now: Double) -> Int {
        let id = nextLineID
        nextLineID += 1
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, history.last != trimmed {
            history.append(trimmed)
            if history.count > Self.historyLimit {
                history.removeFirst(history.count - Self.historyLimit)
            }
        }
        queue.append((id, trimmed))
        startQueued(now: now)
        onChange?()
        return id
    }

    /// The output of a finished line, once; nil while it is queued or runs.
    public func result(of lineID: Int) -> ConsoleLineResult? {
        finished.removeValue(forKey: lineID)
    }

    /// Advances the running line, then starts the next. The host calls it each poll.
    public func poll(now: Double) {
        guard var current = running else { return }
        switch current.job {
        case let .game(wait):
            let step = wait.poll(now)
            guard let finish = step.finish else { return }
            report(finish, into: &current.result)
            complete(current)
        case let .cli(job):
            let step = job.poll()
            for line in step.lines {
                append(.output, line, into: &current.result)
            }
            running = current
            guard let code = step.exitCode else {
                if !step.lines.isEmpty {
                    onChange?()
                }
                return
            }
            if code != 0 {
                current.result.ok = false
                append(.error, "openskycli exited with code \(code)", into: &current.result)
            }
            complete(current)
        }
        startQueued(now: now)
        onChange?()
    }

    /// Stops the running line, as Control-C does in a terminal.
    public func cancelRunning() {
        guard var current = running else { return }
        if case let .cli(job) = current.job {
            job.cancel()
        }
        current.result.ok = false
        append(.error, "cancelled", into: &current.result)
        complete(current)
        onChange?()
    }

    /// A line of information, such as the Tab matches, that no command printed.
    public func note(_ text: String) {
        var ignored = ConsoleLineResult()
        append(.info, text, into: &ignored)
        onChange?()
    }

    public func clear() {
        entries.removeAll()
        onChange?()
    }

    private func complete(_ current: Running) {
        finished[current.lineID] = current.result
        running = nil
    }

    private func startQueued(now: Double) {
        while running == nil, !queue.isEmpty {
            let (id, line) = queue.removeFirst()
            var result = ConsoleLineResult()
            append(.input, "> \(line)", into: &result, echo: false)
            if let job = start(line, result: &result, now: now) {
                running = Running(lineID: id, job: job, result: result)
            } else {
                finished[id] = result
            }
        }
    }

    /// Runs `line` at once when it can; returns the job when it must wait.
    private func start(_ line: String, result: inout ConsoleLineResult, now: Double) -> Job? {
        guard !line.isEmpty else { return nil }
        let words: [String]
        do {
            words = try ConsoleWords.split(line)
        } catch {
            fail(error.message, into: &result)
            return nil
        }
        switch ConsoleRoute.of(words, commands: commands) {
        case .clear:
            entries.removeAll()
        case .history:
            for (index, entry) in history.enumerated() {
                append(.output, "\(index + 1)  \(entry)", into: &result)
            }
        case let .help(topic):
            for text in helpLines(topic) {
                append(.info, text, into: &result)
            }
        case let .refused(reason):
            fail(reason, into: &result)
        case let .game(gameWords):
            return startGame(gameWords, result: &result, now: now)
        case let .cli(arguments):
            return startCLI(arguments, result: &result)
        }
        return nil
    }

    private func startGame(
        _ words: [String], result: inout ConsoleLineResult, now: Double
    ) -> Job? {
        if let help = AgentCommandHelp.text(for: words, commands: commands) {
            for text in help.split(separator: "\n", omittingEmptySubsequences: false) {
                append(.info, String(text), into: &result)
            }
            return nil
        }
        let request: AgentRequest
        do {
            request = try AgentCommandLine.request(words, commands: commands)
        } catch {
            fail(error.message, into: &result)
            return nil
        }
        // A console line that runs a console line would wait on itself.
        guard request.command != "console.run" else {
            fail("console run cannot run inside the console", into: &result)
            return nil
        }
        switch router.handle(request, now: now) {
        case let .done(outcome):
            report(outcome, into: &result)
            return nil
        case let .waiting(wait):
            return .game(wait)
        }
    }

    private func startCLI(_ arguments: [String], result: inout ConsoleLineResult) -> Job? {
        guard let cli else {
            fail("openskycli is not available in this build", into: &result)
            return nil
        }
        do {
            return try .cli(cli.start(arguments, dataRoot: router.world?.agentStatus.dataRoot))
        } catch {
            fail(error.message, into: &result)
            return nil
        }
    }

    private func report(
        _ outcome: Result<AgentJSON, AgentFailure>,
        into result: inout ConsoleLineResult
    ) {
        switch outcome {
        case let .success(value):
            for line in AgentCommandLine.textLines(value) {
                append(.output, line, into: &result)
            }
        case let .failure(failure):
            fail("\(failure.code.rawValue): \(failure.message)", into: &result)
        }
    }

    private func fail(_ message: String, into result: inout ConsoleLineResult) {
        result.ok = false
        append(.error, message, into: &result)
    }

    private func append(
        _ kind: ConsoleEntry.Kind, _ text: String, into result: inout ConsoleLineResult,
        echo: Bool = true
    ) {
        if echo {
            result.lines.append(text)
        }
        entries.append(ConsoleEntry(id: nextEntryID, kind: kind, text: text))
        nextEntryID += 1
        if entries.count > Self.entryLimit {
            entries.removeFirst(entries.count - Self.entryLimit)
        }
    }
}
