// `game run` script parsing and the `expect` check.

import OpenSkyAgentControl
import Testing

struct AgentScriptTests {
    @Test func commentsAndBlankLinesAreSkippedAndLineNumbersKept() throws {
        let steps = try AgentScript.parse("""
        # setup
        {"command":"time.pause"}

        {"command":"input.hold","args":{"action":"forward","frames":60},"expect":{"released":true}}
        """)
        #expect(steps.map(\.request.command) == ["time.pause", "input.hold"])
        #expect(steps.map(\.lineNumber) == [2, 4])
        #expect(steps[1].request.args["frames"]?.intValue == 60)
        #expect(steps[1].expect["released"] == true)
    }

    @Test func aBrokenLineNamesItsNumber() {
        #expect(throws: AgentFailure(.malformedRequest, "line 2: no command")) {
            try AgentScript.parse("{\"command\":\"status\"}\n{\"args\":{}}")
        }
    }

    @Test func expectationsCompareNumbersWithATolerance() {
        let result: AgentJSON = ["position": [1.00001, 2, 3], "menu": ["top": "InventoryMenu"]]
        #expect(AgentScript.mismatches(
            of: result,
            against: ["position.0": 1, "menu.top": "InventoryMenu"]
        )
        .isEmpty)
        #expect(AgentScript.mismatches(of: result, against: ["position.1": 2.5]).count == 1)
        #expect(AgentScript.mismatches(of: result, against: ["missing": true]).count == 1)
    }

    @Test func aRecordedLineReplays() throws {
        let request = AgentRequest(id: 4, command: "debug.teleport", args: ["cell": "Whiterun"])
        let replayed = try AgentScript.parse(AgentScript.line(for: request))
        #expect(replayed.first?.request.command == "debug.teleport")
        #expect(replayed.first?.request.args == request.args)
    }

    @Test func anUntilCheckRepeatsTheStep() throws {
        let steps = try AgentScript.parse("""
        {"command":"time.step","args":{"n":1800},"until":{"command":"state.quest",\
        "args":{"id":"MQ101"},"expect":{"stage":{">=":160}},"times":20}}
        """)
        let until = try #require(steps.first?.until)
        #expect(until.request.command == "state.quest")
        #expect(until.request.args["id"] == "MQ101")
        #expect(until.times == 20)
        #expect(AgentScript.mismatches(of: ["stage": 160], against: until.expect).isEmpty)
        #expect(AgentScript.mismatches(of: ["stage": 130], against: until.expect).count == 1)
    }

    @Test func anUntilCheckNeedsACountOfRuns() {
        #expect(throws: AgentFailure(
            .malformedRequest, "line 1: until needs times, 1 to 10000"
        )) {
            try AgentScript.parse(#"{"command":"status","until":{"command":"status"}}"#)
        }
    }

    @Test func objectsCompareAndSearch() {
        let result: AgentJSON = ["stagesDone": [10, 40], "cell": "HelgenKeep01", "hp": 50]
        #expect(AgentScript.mismatches(of: result, against: [
            "stagesDone": ["contains": 40], "cell": ["contains": "Keep"],
            "hp": ["<=": 50, "!=": 0]
        ]).isEmpty)
        #expect(AgentScript.mismatches(of: result, against: ["stagesDone": ["contains": 50]])
            .count == 1)
    }
}
