// The console's child process: a real program's output arrives line by line, its exit
// code ends the job, and a cancel stops it.

import Foundation
import OpenSkyAgentControl
import Testing

@MainActor
struct ConsoleCLIProcessTests {
    /// Polls until the job ends, for at most 10 s, and returns every line and the code.
    private func finish(_ job: any ConsoleCLIJob) -> (lines: [String], code: Int32?) {
        var lines: [String] = []
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            let step = job.poll()
            lines += step.lines
            if let code = step.exitCode {
                return (lines, code)
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return (lines, nil)
    }

    @Test func theOutputArrivesInLinesAndTheExitCodeEndsTheJob() throws {
        let runner = ConsoleCLIProcessRunner(
            executable: URL(fileURLWithPath: "/bin/sh"), environment: [:]
        )
        let job = try runner.start(
            ["-c", #"printf 'one\ntwo\n%s' "$OPENSKY_DATA_ROOT"; exit 3"#], dataRoot: "/data"
        )
        let result = finish(job)
        #expect(result.lines == ["one", "two", "/data"])
        #expect(result.code == 3)
    }

    @Test func aMissingProgramIsNotReady() {
        let runner = ConsoleCLIProcessRunner(
            executable: URL(fileURLWithPath: "/nonexistent/openskycli")
        )
        #expect(throws: AgentFailure.self) { try runner.start([], dataRoot: nil) }
    }

    @Test func aCancelStopsTheProgram() throws {
        let runner = ConsoleCLIProcessRunner(executable: URL(fileURLWithPath: "/bin/sleep"))
        let job = try runner.start(["30"], dataRoot: nil)
        job.cancel()
        let result = finish(job)
        #expect(result.code != nil)
        #expect(result.code != 0)
    }
}
