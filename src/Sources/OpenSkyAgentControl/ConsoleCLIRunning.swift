// The port the console runs `openskycli` through. The app starts the bundled binary as
// a process; a test passes a fake. Polled on the main actor, so no callback crosses threads.

import Foundation

/// What a running `openskycli` process reports on one poll.
nonisolated public struct ConsoleCLIStep: Equatable, Sendable {
    /// Whole output lines since the last poll, standard output and error mixed.
    public var lines: [String]
    /// Set once the process ended.
    public var exitCode: Int32?

    public init(lines: [String], exitCode: Int32?) {
        self.lines = lines
        self.exitCode = exitCode
    }
}

public protocol ConsoleCLIJob: AnyObject {
    func poll() -> ConsoleCLIStep
    func cancel()
}

public protocol ConsoleCLIRunning: AnyObject {
    /// `arguments` follow `openskycli`. `dataRoot` is the game's, so the run reads the
    /// same install.
    func start(_ arguments: [String], dataRoot: String?) throws(AgentFailure) -> any ConsoleCLIJob
}
