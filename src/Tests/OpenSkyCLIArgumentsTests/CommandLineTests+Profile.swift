// The profile commands read a recording over a frame range or a main quest stage.

import OpenSkyCLIArguments
import Testing

extension CommandLineTests {
    @Test func profileReportTakesARangeAndAQuestStage() throws {
        let report = try command(
            [
                "profile", "report", "a.sqlite", "--frames", "100-500", "--quest", "MQ101",
                "--quest-stage", "10", "--top", "5"
            ],
            as: ProfileArguments.Report.self
        )
        #expect(report.recording == "a.sqlite")
        #expect(try report.filter.frameRange == 100 ... 500)
        #expect(report.filter.quest == "MQ101")
        #expect(report.filter.questStage == 10)
        #expect(report.filter.top == 5)
        let compare = try command(
            ["profile", "compare", "a.sqlite", "b.sqlite"], as: ProfileArguments.Compare.self
        )
        #expect(compare.other == "b.sqlite")
        #expect(try compare.filter.frameRange == nil)
        let usage = OpenSkyCommandLine.usageExitCode
        #expect(exitCode(["profile", "report", "a.sqlite", "--frames", "9-1"]) == usage)
        #expect(exitCode(["profile", "report", "a.sqlite", "--frames", "1"]) == usage)
        #expect(exitCode(["profile", "report", "a.sqlite", "--top", "0"]) == usage)
        #expect(exitCode(["profile", "compare", "a.sqlite"]) == usage)
    }

    @Test func profileRecordTakesAStartAndFrameCounts() throws {
        let record = try command(
            [
                "profile", "record", "--at", "cell:RiftenRaggedFlagon", "--frames", "300",
                "--warm-up", "0", "--set", "graphics.bSAOEnable=off", "--out", "run"
            ],
            as: ProfileArguments.Record.self
        )
        #expect(record.at == "cell:RiftenRaggedFlagon")
        #expect(record.frames == 300)
        #expect(record.warmUp == 0)
        #expect(record.set == "graphics.bSAOEnable=off")
        #expect(record.out == "run")
        #expect(!record.hidden)
        let usage = OpenSkyCommandLine.usageExitCode
        #expect(exitCode(["profile", "record", "--frames", "0"]) == usage)
        #expect(exitCode(["profile", "record", "--warm-up", "-1"]) == usage)
    }
}
