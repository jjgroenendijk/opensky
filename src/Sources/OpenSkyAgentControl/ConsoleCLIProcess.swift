// Runs `openskycli` as a child process for the console. The pipe is read without
// blocking on each poll, so no thread or callback is involved
// (docs/opensky/decisions/concurrency.md).

#if os(macOS)
    import Darwin
    public import Foundation

    public final class ConsoleCLIProcessRunner: ConsoleCLIRunning {
        public let executable: URL
        private let environment: [String: String]

        /// `executable` is the `openskycli` binary; the app passes the one beside its own.
        public init(
            executable: URL, environment: [String: String] = ProcessInfo.processInfo.environment
        ) {
            self.executable = executable
            self.environment = environment
        }

        public func start(
            _ arguments: [String], dataRoot: String?
        ) throws(AgentFailure) -> any ConsoleCLIJob {
            guard FileManager.default.isExecutableFile(atPath: executable.path) else {
                throw AgentFailure(.notReady, "no openskycli at \(executable.path)")
            }
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            var environment = environment
            if let dataRoot {
                environment["OPENSKY_DATA_ROOT"] = dataRoot
            }
            process.environment = environment
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.standardInput = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                throw AgentFailure(
                    .failed,
                    "openskycli did not start: \(error.localizedDescription)"
                )
            }
            // The child holds its own copy of the write end; closing ours lets EOF arrive.
            try? pipe.fileHandleForWriting.close()
            let descriptor = pipe.fileHandleForReading.fileDescriptor
            AgentSocketCalls.setNonBlocking(descriptor)
            return ConsoleCLIProcessJob(process: process, pipe: pipe)
        }
    }

    final class ConsoleCLIProcessJob: ConsoleCLIJob {
        private let process: Process
        private let pipe: Pipe
        private var partial = Data()
        private var reachedEnd = false

        init(process: Process, pipe: Pipe) {
            self.process = process
            self.pipe = pipe
        }

        func poll() -> ConsoleCLIStep {
            if !reachedEnd {
                if
                    let data = AgentSocketCalls
                        .readAvailable(pipe.fileHandleForReading.fileDescriptor)
                {
                    partial.append(data)
                } else {
                    reachedEnd = true
                }
            }
            var lines: [String] = []
            while let newline = partial.firstIndex(of: 0x0A) {
                lines.append(Self.text(partial[partial.startIndex ..< newline]))
                partial = Data(partial[partial.index(after: newline)...])
            }
            guard reachedEnd, !process.isRunning else {
                return ConsoleCLIStep(lines: lines, exitCode: nil)
            }
            if !partial.isEmpty {
                lines.append(Self.text(partial))
                partial.removeAll()
            }
            try? pipe.fileHandleForReading.close()
            return ConsoleCLIStep(lines: lines, exitCode: process.terminationStatus)
        }

        /// Bytes that are not UTF-8 still print, read as Latin-1.
        private static func text(_ bytes: Data) -> String {
            String(bytes: bytes, encoding: .utf8)
                ?? String(bytes: bytes, encoding: .isoLatin1) ?? ""
        }

        func cancel() {
            if process.isRunning {
                process.terminate()
            }
        }
    }
#endif
