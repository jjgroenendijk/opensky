// The angle command, parsed with no socket and no game.

import OpenSkyAgentControl
import Testing

struct AgentAngleCommandTests {
    private static func parse(_ words: [String]) throws -> AgentDebugCommand {
        let request = try AgentCommandLine.request(words)
        return try AgentDebugCommand.parse(
            "angle", AgentArguments(command: "test", values: request.args)
        )
    }

    @Test func angleNamesTheReferenceAndTheDegrees() throws {
        #expect(try Self.parse(["debug", "angle", "1A2B", "10,-20,90"])
            == .angle(reference: "1A2B", degrees: SIMD3(10, -20, 90)))
    }

    @Test func aMissingAngleIsRefused() {
        #expect(throws: AgentFailure.self) {
            try Self.parse(["debug", "angle", "1A2B"])
        }
    }
}
