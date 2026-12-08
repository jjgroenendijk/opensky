// A frame profile recording written to SQLite and read back, and the report over it.

import Foundation
import OpenSkyDiagnostics
import OpenSkyFormatsCore
import Testing

struct FrameProfileStoreTests {
    private static let stages = [
        FrameProfileStage(id: 0, parent: nil, name: "simulation", lane: .main),
        FrameProfileStage(id: 1, parent: 0, name: "physics", lane: .main),
        FrameProfileStage(id: 2, parent: nil, name: "gpu", lane: .gpu),
        FrameProfileStage(id: 3, parent: 2, name: "opaque", lane: .gpu)
    ]

    private static func frame(_ index: Int, quest: String, stage: Int) -> FrameProfileFrame {
        FrameProfileFrame(
            index: index, renderFrame: 100 + index, startMS: Double(index) * 16,
            intervalMS: index == 0 ? nil : 16, cpuMS: 10, gpuMS: 8,
            context: FrameProfileContext(
                gameDays: 1.5, worldspace: "Tamriel", cell: "4,-5", position: [1, 2, 3],
                quest: quest, questStage: stage
            ),
            samples: [
                FrameProfileSample(stage: 0, milliseconds: 6, calls: 1),
                FrameProfileSample(stage: 1, milliseconds: Double(index + 1), calls: 2),
                FrameProfileSample(stage: 3, milliseconds: 5, calls: 1)
            ]
        )
    }

    private static func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "FrameProfile-\(UUID().uuidString).sqlite")
    }

    private static func record(_ frames: [FrameProfileFrame]) throws -> URL {
        let url = temporaryURL()
        let writer = try FrameProfileWriter(url: url, facts: ["app": "test"])
        writer.write(FrameProfileBatch(stages: stages, frames: Array(frames.prefix(2))))
        writer.write(FrameProfileBatch(stages: [], frames: Array(frames.dropFirst(2))))
        writer.finish()
        return url
    }

    @Test func aRecordingReadsBackWhatWasWritten() throws {
        let url = try Self.record([
            Self.frame(0, quest: "MQ101", stage: 10), Self.frame(1, quest: "MQ101", stage: 10),
            Self.frame(2, quest: "MQ101", stage: 20)
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let reader = try FrameProfileReader(url: url)

        #expect(try reader.facts()["app"] == "test")
        #expect(try reader.stages() == Self.stages)
        #expect(try reader.frameTimes(FrameProfileFilter()).count == 3)
        let totals = try reader.stageTotals(FrameProfileFilter())
        #expect(totals[1] == FrameProfileStageTotal(milliseconds: 6, calls: 6))
        let spans = try reader.questSpans()
        #expect(spans.map(\.stage) == [10, 20])
        #expect(spans.map(\.frames) == [2, 1])
        #expect(spans[0].firstFrame == 0)
        #expect(spans[0].lastFrame == 1)
    }

    @Test func aFilterCoversOnlyItsFrames() throws {
        let url = try Self.record([
            Self.frame(0, quest: "MQ101", stage: 10), Self.frame(1, quest: "MQ101", stage: 10),
            Self.frame(2, quest: "MQ101", stage: 20)
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let reader = try FrameProfileReader(url: url)

        let stage = try reader.stageTotals(FrameProfileFilter(quest: "mq101", questStage: 20))
        #expect(stage[1]?.milliseconds == 3)
        let range = try reader.stageTotals(FrameProfileFilter(frames: 0 ... 1))
        #expect(range[1]?.milliseconds == 3)
    }

    @MainActor @Test func aProfilerNamesTheFileItRecordsInto() throws {
        let url = Self.temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let profiler = FrameProfiler()
        #expect(profiler.recordingPath == nil)
        try profiler.start(FrameProfileWriter(url: url))
        #expect(profiler.recordingPath == url.path(percentEncoded: false))
        profiler.stop()
    }

    @Test func aWriterRefusesAnExistingFile() throws {
        let url = Self.temporaryURL()
        try Data().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: SQLiteError.self) { try FrameProfileWriter(url: url) }
    }

    @Test func aReportOfARecordingNamesItsStagesAndQuestStages() throws {
        let url = try Self.record([
            Self.frame(0, quest: "MQ101", stage: 10), Self.frame(1, quest: "MQ101", stage: 20)
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let reader = try FrameProfileReader(url: url)

        let summary = try reader.summary(FrameProfileFilter(quest: "MQ101", questStage: 20))
        #expect(summary.frameCount == 1)
        let lines = FrameProfileReportText.summary(summary, top: 5)
        #expect(lines.contains { $0.hasSuffix("simulation/physics") && $0.contains("2.000") })
        #expect(lines.contains { $0.hasSuffix("gpu/opaque") })
        let spans = try FrameProfileReportText.questSpans(reader.questSpans())
        #expect(spans.contains { $0.contains("MQ101") && $0.contains("20") && $0.contains("1-1") })
    }

    @Test func aFileThatIsNoDatabaseFailsWithSQLiteText() throws {
        let url = Self.temporaryURL()
        try Data("not a database, only text".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let failure = #expect(throws: SQLiteError.self) { try FrameProfileReader(url: url).stages()
        }
        #expect(failure?.description.contains("not a database") == true)
    }

    @Test func aMissingRecordingFailsLoud() {
        #expect(throws: SQLiteError.self) { try FrameProfileReader(url: Self.temporaryURL()) }
    }
}

struct FrameProfileSummaryTests {
    private static let stages = [
        FrameProfileStage(id: 0, parent: nil, name: "simulation", lane: .main),
        FrameProfileStage(id: 1, parent: 0, name: "physics", lane: .main),
        FrameProfileStage(id: 2, parent: nil, name: "audio", lane: .main),
        FrameProfileStage(id: 3, parent: nil, name: "gpu", lane: .gpu),
        FrameProfileStage(id: 4, parent: 3, name: "opaque", lane: .gpu)
    ]

    private static func summary(physicsMS: Double) -> FrameProfileSummary {
        FrameProfileSummary(
            stages: stages,
            frames: [
                FrameProfileFrameTimes(intervalMS: nil, cpuMS: 6 + physicsMS / 2, gpuMS: 8),
                FrameProfileFrameTimes(intervalMS: 20, cpuMS: 6 + physicsMS / 2, gpuMS: 8)
            ],
            totals: [
                0: FrameProfileStageTotal(milliseconds: 4 + physicsMS, calls: 2),
                1: FrameProfileStageTotal(milliseconds: physicsMS, calls: 4),
                2: FrameProfileStageTotal(milliseconds: 4, calls: 2),
                3: FrameProfileStageTotal(milliseconds: 10, calls: 2),
                4: FrameProfileStageTotal(milliseconds: 10, calls: 2)
            ]
        )
    }

    @Test func ownTimesOfTheMainLaneAddUpToTheFrame() throws {
        let summary = Self.summary(physicsMS: 8)
        let main = summary.top(.main, count: 10)
        #expect(main.map(\.path) == ["simulation/physics", "(untimed)", "audio", "simulation"])
        let physics = try #require(main.first)
        #expect(physics.selfMS == 4)
        #expect(physics.totalMS == 4)
        #expect(physics.callsPerFrame == 2)
        #expect(physics.share == 0.4)
        #expect(main.map(\.selfMS).reduce(0, +) == 10)
        #expect(summary.frameMS?.mean == 20)
        #expect(summary.gpuMS?.mean == 8)
    }

    @Test func gpuRowsShareTheGPUTime() throws {
        let gpu = Self.summary(physicsMS: 8).top(.gpu, count: 10)
        let opaque = try #require(gpu.first)
        #expect(opaque.path == "gpu/opaque")
        #expect(opaque.share == 5.0 / 8.0)
        #expect(gpu.last?.selfMS == 0)
    }

    @Test func aComparisonListsTheLargestChangeFirst() throws {
        let differences = FrameProfileComparison.differences(
            base: Self.summary(physicsMS: 8), other: Self.summary(physicsMS: 2)
        )
        let first = try #require(differences.first)
        #expect(first.path == "simulation/physics")
        #expect(first.deltaMS == -3)
        let lines = FrameProfileReportText.comparison(
            base: Self.summary(physicsMS: 8), other: Self.summary(physicsMS: 2), top: 3
        )
        #expect(lines.contains { $0.contains("-3.000") && $0.hasSuffix("simulation/physics") })
    }

    @Test func percentilesUseTheNearestRank() throws {
        let spread = try #require(FrameProfileSpread((1 ... 20).map(Double.init)))
        #expect(spread.p50 == 10)
        #expect(spread.p95 == 19)
        #expect(spread.max == 20)
        #expect(FrameProfileSpread([]) == nil)
    }

    @Test func anEmptyRangeReportsNoRows() {
        let summary = FrameProfileSummary(stages: Self.stages, frames: [], totals: [:])
        #expect(summary.rows.isEmpty)
        #expect(FrameProfileReportText.summary(summary, top: 5) == ["0 frames"])
    }
}
