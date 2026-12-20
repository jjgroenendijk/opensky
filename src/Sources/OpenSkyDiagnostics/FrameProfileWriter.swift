// Writes a frame profile recording into one SQLite file, on its own queue
// (docs/opensky/tools/frame-profiler.md#the-database).

public import Foundation
public import OpenSkyFormatsCore
import Synchronization

nonisolated enum FrameProfileSchema {
    static let version = 1

    static let create = """
    CREATE TABLE recording(key TEXT PRIMARY KEY, value TEXT NOT NULL);
    CREATE TABLE stage(
        id INTEGER PRIMARY KEY, parent INTEGER, name TEXT NOT NULL, lane TEXT NOT NULL);
    CREATE TABLE frame(
        frame INTEGER PRIMARY KEY, render_frame INTEGER NOT NULL, start_ms REAL NOT NULL,
        interval_ms REAL, cpu_ms REAL NOT NULL, gpu_ms REAL, game_days REAL, worldspace TEXT,
        cell TEXT, x REAL, y REAL, z REAL, quest TEXT, quest_stage INTEGER);
    CREATE TABLE sample(
        frame INTEGER NOT NULL, stage INTEGER NOT NULL, ms REAL NOT NULL,
        calls INTEGER NOT NULL);
    CREATE INDEX sample_frame ON sample(frame);
    """

    static let insertStage = "INSERT INTO stage VALUES (?, ?, ?, ?)"
    static let insertFrame = "INSERT INTO frame VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
    static let insertSample = "INSERT INTO sample VALUES (?, ?, ?, ?)"
}

/// Opens the file at once, so a bad path fails when the recording starts.
nonisolated public final class FrameProfileWriter: FrameProfileSink {
    public let url: URL
    private let queue = DispatchQueue(
        label: "nl.jjgroenendijk.opensky.frame-profile",
        qos: .utility
    )
    private let database: Mutex<FrameProfileDatabaseWriter?>

    /// `facts` go in the `recording` table, such as the app version.
    public init(url: URL, facts: [String: String] = [:]) throws(SQLiteError) {
        self.url = url
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            throw SQLiteError("\(url.path(percentEncoded: false)) exists already")
        }
        let writer = try FrameProfileDatabaseWriter(url: url)
        var all = facts
        all["schema"] = String(FrameProfileSchema.version)
        try writer.record(all)
        database = Mutex(writer)
    }

    public func write(_ batch: FrameProfileBatch) {
        queue.async { [self] in
            database.withLock { writer in
                guard let writer else { return }
                attempt { try writer.insert(batch) }
            }
        }
    }

    /// Waits until every batch is in the file, then closes it.
    public func finish() {
        queue.sync {
            database.withLock { $0 = nil }
        }
    }
}

extension FrameProfiler {
    /// The file this profiler records into, when it records into one.
    public var recordingPath: String? {
        (sink as? FrameProfileWriter)?.url.path(percentEncoded: false)
    }
}

nonisolated final class FrameProfileDatabaseWriter {
    private let database: SQLiteDatabase
    private let stage: SQLiteStatement
    private let frame: SQLiteStatement
    private let sample: SQLiteStatement

    init(url: URL) throws(SQLiteError) {
        database = try SQLiteDatabase(url: url, readOnly: false)
        // A lost recording on a crash costs little; a stalled write queue costs frames.
        try database.execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=OFF;")
        try database.execute(FrameProfileSchema.create)
        stage = try database.prepare(FrameProfileSchema.insertStage)
        frame = try database.prepare(FrameProfileSchema.insertFrame)
        sample = try database.prepare(FrameProfileSchema.insertSample)
    }

    func record(_ facts: [String: String]) throws(SQLiteError) {
        let statement = try database.prepare("INSERT INTO recording VALUES (?, ?)")
        for (key, value) in facts.sorted(by: { $0.key < $1.key }) {
            try statement.run([.text(key), .text(value)])
        }
    }

    func insert(_ batch: FrameProfileBatch) throws(SQLiteError) {
        try database.execute("BEGIN")
        do {
            for row in batch.stages {
                try stage.run([
                    .integer(Int64(row.id)), row.parent.map { .integer(Int64($0)) } ?? .null,
                    .text(row.name), .text(row.lane.rawValue)
                ])
            }
            for row in batch.frames {
                try insert(row)
            }
            try database.execute("COMMIT")
        } catch {
            attempt { try database.execute("ROLLBACK") }
            throw error
        }
    }

    private func insert(_ row: FrameProfileFrame) throws(SQLiteError) {
        let context = row.context
        let position = context.position
        try frame.run([
            .integer(Int64(row.index)), .integer(Int64(row.renderFrame)), .real(row.startMS),
            Self.real(row.intervalMS), .real(row.cpuMS), Self.real(row.gpuMS),
            Self.real(context.gameDays), Self.text(context.worldspace), Self.text(context.cell),
            Self.real(position.map { Double($0.x) }), Self.real(position.map { Double($0.y) }),
            Self.real(position.map { Double($0.z) }), Self.text(context.quest),
            context.questStage.map { .integer(Int64($0)) } ?? .null
        ])
        for entry in row.samples {
            try sample.run([
                .integer(Int64(row.index)), .integer(Int64(entry.stage)),
                .real(entry.milliseconds), .integer(Int64(entry.calls))
            ])
        }
    }

    private static func real(_ value: Double?) -> SQLiteValue {
        value.map { .real($0) } ?? .null
    }

    private static func text(_ value: String?) -> SQLiteValue {
        value.map { .text($0) } ?? .null
    }
}
