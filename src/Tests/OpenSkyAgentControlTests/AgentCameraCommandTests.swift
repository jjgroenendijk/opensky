// The camera debug commands, as scripts type them.

import Foundation
import OpenSkyAgentControl
import Testing

struct AgentCameraCommandTests {
    private func args(_ values: [String: AgentJSON]) -> AgentArguments {
        AgentArguments(command: "test", values: values)
    }

    @Test func seatLookTakesTheYawAndAnOptionalCartSwitch() throws {
        let request = try AgentCommandLine.request(["debug", "seatlook", "-30", "on"])
        #expect(try AgentDebugCommand.parse("seatlook", args(request.args))
            == .seatedLook(yawDegrees: -30, cartView: true))
        let bare = try AgentCommandLine.request(["debug", "seatlook", "45"])
        #expect(try AgentDebugCommand.parse("seatlook", args(bare.args))
            == .seatedLook(yawDegrees: 45, cartView: nil))
    }

    @Test func cameraNamesTheMode() throws {
        let request = try AgentCommandLine.request(["debug", "camera", "fly"])
        #expect(try AgentDebugCommand.parse("camera", args(request.args)) == .camera(mode: "fly"))
    }
}
