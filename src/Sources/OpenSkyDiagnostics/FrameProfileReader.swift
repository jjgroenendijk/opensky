// Reads a frame profile recording back for the report (docs/opensky/tools/frame-profiler.md).

public import Foundation
public import OpenSkyFormatsCore

/// Which frames of a recording a report covers. Empty fields cover every frame.
nonisolated public struct FrameProfileFilter: Equatable, Sendable {
    public var frames: ClosedRange<Int>?
    public var quest: String?
    public var questStage: Int?

    public init(frames: ClosedRange<Int>? = nil, quest: String? = nil, questStage: Int? = nil) {
        self.frames = frames
        self.quest = quest
        self.questStage = questStage
    }

    /// The `WHERE` clause over the `frame` table, and its values.
    var clause: (sql: String, values: [SQLiteValue]) {
        var terms: [String] = []
        var values: [SQLiteValue] = []
        if let frames {
            terms.append("frame BETWEEN ? AND ?")
            values += [.integer(Int64(frames.lowerBound)), .integer(Int64(frames.upperBound))]
        }
        if let quest {
            terms.append("quest = ? COLLATE NOCASE")
            values.append(.text(quest))
        }
        if let questStage {
            terms.append("quest_stage = ?")
            values.append(.integer(Int64(questStage)))
        }
        return (terms.isEmpty ? "1" : terms.joined(separator: " AND "), values)
    }
}

/// The times of one recorded frame.
nonisolated public struct FrameProfileFrameTimes: Equatable, Sendable {
    public let intervalMS: Double?
    public let cpuMS: Double
    public let gpuMS: Double?

    public init(intervalMS: Double?, cpuMS: Double, gpuMS: Double?) {
        self.intervalMS = intervalMS
        self.cpuMS = cpuMS
        self.gpuMS = gpuMS
    }
}

/// A stage's time summed over the covered frames.
nonisolated public struct FrameProfileStageTotal: Equatable, Sendable {
    public let milliseconds: Double
    public let calls: Int

    public init(milliseconds: Double, calls: Int) {
        self.milliseconds = milliseconds
        self.calls = calls
    }
}

/// A stretch of frames with one main quest stage.
nonisolated public struct FrameProfileQuestSpan: Equatable, Sendable {
    public let quest: String?
    public let stage: Int?
    public let frames: Int
    public let firstFrame: Int
    public let lastFrame: Int
    public let averageCPUMS: Double
}

nonisolated public final class FrameProfileReader {
    public let url: URL
    private let database: SQLiteDatabase

    public init(url: URL) throws(SQLiteError) {
        self.url = url
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            throw SQLiteError("no recording at \(url.path(percentEncoded: false))")
        }
        database = try SQLiteDatabase(url: url, readOnly: true)
    }

    public func facts() throws(SQLiteError) -> [String: String] {
        let pairs = try database.rows("SELECT key, value FROM recording") {
            ($0.text(0) ?? "", $0.text(1) ?? "")
        }
        return Dictionary(pairs) { _, last in last }
    }

    public func stages() throws(SQLiteError) -> [FrameProfileStage] {
        try database.rows("SELECT id, parent, name, lane FROM stage ORDER BY id") { row in
            FrameProfileStage(
                id: Int32(row.integer(0) ?? 0),
                parent: row.integer(1).map { Int32($0) },
                name: row.text(2) ?? "",
                lane: FrameProfileLane(rawValue: row.text(3) ?? "") ?? .main
            )
        }
    }

    public func frameTimes(_ filter: FrameProfileFilter) throws(SQLiteError)
        -> [FrameProfileFrameTimes]
    {
        let clause = filter.clause
        return try database.rows(
            "SELECT interval_ms, cpu_ms, gpu_ms FROM frame WHERE \(clause.sql) ORDER BY frame",
            clause.values
        ) { row in
            FrameProfileFrameTimes(
                intervalMS: row.real(0), cpuMS: row.real(1) ?? 0, gpuMS: row.real(2)
            )
        }
    }

    public func stageTotals(_ filter: FrameProfileFilter) throws(SQLiteError)
        -> [Int32: FrameProfileStageTotal]
    {
        let clause = filter.clause
        let rows = try database.rows(
            """
            SELECT stage, SUM(ms), SUM(calls) FROM sample
            WHERE frame IN (SELECT frame FROM frame WHERE \(clause.sql)) GROUP BY stage
            """,
            clause.values
        ) { row in
            (
                Int32(row.integer(0) ?? 0),
                FrameProfileStageTotal(
                    milliseconds: row.real(1) ?? 0, calls: Int(row.integer(2) ?? 0)
                )
            )
        }
        return Dictionary(rows) { _, last in last }
    }

    /// Each main quest stage the recording passed through, in the order it began.
    public func questSpans() throws(SQLiteError) -> [FrameProfileQuestSpan] {
        try database.rows(
            """
            SELECT quest, quest_stage, COUNT(*), MIN(frame), MAX(frame), AVG(cpu_ms)
            FROM frame GROUP BY quest, quest_stage ORDER BY MIN(frame)
            """
        ) { row in
            FrameProfileQuestSpan(
                quest: row.text(0),
                stage: row.integer(1).map { Int($0) },
                frames: Int(row.integer(2) ?? 0),
                firstFrame: Int(row.integer(3) ?? 0),
                lastFrame: Int(row.integer(4) ?? 0),
                averageCPUMS: row.real(5) ?? 0
            )
        }
    }

    /// The stages, frames, and totals a report over `filter` needs.
    public func summary(_ filter: FrameProfileFilter) throws(SQLiteError) -> FrameProfileSummary {
        try FrameProfileSummary(
            stages: stages(), frames: frameTimes(filter), totals: stageTotals(filter)
        )
    }
}
