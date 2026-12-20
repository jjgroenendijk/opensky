// The report over a frame profile recording: per-frame time of each stage, its own time
// without the stages inside it, and its share of the frame (docs/opensky/tools/frame-profiler.md).

import Foundation
public import OpenSkyFormatsCore

/// The mean and spread of a time over the covered frames.
nonisolated public struct FrameProfileSpread: Equatable, Sendable {
    public let mean: Double
    public let p50: Double
    public let p95: Double
    public let max: Double

    public init?(_ values: [Double]) {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        mean = sorted.reduce(0, +) / Double(sorted.count)
        p50 = Self.percentile(sorted, 0.5)
        p95 = Self.percentile(sorted, 0.95)
        max = sorted[sorted.count - 1]
    }

    /// Nearest rank, so the value is one that a frame really had.
    static func percentile(_ sorted: [Double], _ fraction: Double) -> Double {
        let rank = Int((fraction * Double(sorted.count)).rounded(.up))
        return sorted[Swift.max(0, Swift.min(sorted.count - 1, rank - 1))]
    }
}

/// One stage of the report, in milliseconds per covered frame.
nonisolated public struct FrameProfileStageRow: Equatable, Sendable {
    /// Stage names from the root, joined by `/`.
    public let path: String
    public let lane: FrameProfileLane
    /// With the stages inside it.
    public let totalMS: Double
    /// Without the stages inside it, so the rows of a lane add up to its frame time.
    public let selfMS: Double
    public let callsPerFrame: Double
    /// `selfMS` over the lane's mean frame time: CPU for `main`, GPU for `gpu`.
    public let share: Double

    /// The main-thread frame time no stage measured.
    public static let untimedPath = "(untimed)"
}

nonisolated public struct FrameProfileSummary: Equatable, Sendable {
    public let frameCount: Int
    public let frameMS: FrameProfileSpread?
    public let cpuMS: FrameProfileSpread?
    public let gpuMS: FrameProfileSpread?
    public let rows: [FrameProfileStageRow]

    public init(
        stages: [FrameProfileStage],
        frames: [FrameProfileFrameTimes],
        totals: [Int32: FrameProfileStageTotal]
    ) {
        frameCount = frames.count
        frameMS = FrameProfileSpread(frames.compactMap(\.intervalMS))
        cpuMS = FrameProfileSpread(frames.map(\.cpuMS))
        gpuMS = FrameProfileSpread(frames.compactMap(\.gpuMS))
        guard !frames.isEmpty else {
            rows = []
            return
        }
        rows = Self.rows(
            stages: stages, totals: totals, frames: Double(frames.count),
            means: (cpu: cpuMS?.mean ?? 0, gpu: gpuMS?.mean ?? 0)
        )
    }

    /// Rows sorted by own time, largest first, in each lane.
    public func top(_ lane: FrameProfileLane, count: Int) -> [FrameProfileStageRow] {
        Array(rows.filter { $0.lane == lane }.prefix(count))
    }

    private static func rows(
        stages: [FrameProfileStage],
        totals: [Int32: FrameProfileStageTotal],
        frames: Double,
        means: (cpu: Double, gpu: Double)
    ) -> [FrameProfileStageRow] {
        let cpuMean = means.cpu
        let byID = Dictionary(stages.map { ($0.id, $0) }) { first, _ in first }
        var childTotals: [Int32: Double] = [:]
        var rootMainTotal = 0.0
        for stage in stages {
            let total = totals[stage.id]?.milliseconds ?? 0
            if let parent = stage.parent {
                childTotals[parent, default: 0] += total
            } else if stage.lane == .main {
                rootMainTotal += total
            }
        }
        var rows: [FrameProfileStageRow] = stages.compactMap { stage in
            guard let total = totals[stage.id] else { return nil }
            let selfMS = (total.milliseconds - (childTotals[stage.id] ?? 0)) / frames
            let mean = stage.lane == .main ? cpuMean : means.gpu
            return FrameProfileStageRow(
                path: path(of: stage, in: byID),
                lane: stage.lane,
                totalMS: total.milliseconds / frames,
                selfMS: selfMS,
                callsPerFrame: Double(total.calls) / frames,
                share: mean > 0 ? selfMS / mean : 0
            )
        }
        let untimed = Swift.max(0, cpuMean - rootMainTotal / frames)
        rows.append(FrameProfileStageRow(
            path: FrameProfileStageRow.untimedPath, lane: .main, totalMS: untimed,
            selfMS: untimed, callsPerFrame: 0, share: cpuMean > 0 ? untimed / cpuMean : 0
        ))
        return rows.sorted { ($0.selfMS, $1.path) > ($1.selfMS, $0.path) }
    }

    private static func path(
        of stage: FrameProfileStage,
        in byID: [Int32: FrameProfileStage]
    ) -> String {
        var names = [stage.name]
        var parent = stage.parent
        while let id = parent, let next = byID[id], names.count < 64 {
            names.append(next.name)
            parent = next.parent
        }
        return names.reversed().joined(separator: "/")
    }
}

/// One stage in two recordings, matched by path and lane.
nonisolated public struct FrameProfileDifference: Equatable, Sendable {
    public let path: String
    public let lane: FrameProfileLane
    public let baseMS: Double
    public let otherMS: Double

    public var deltaMS: Double {
        otherMS - baseMS
    }
}

nonisolated public enum FrameProfileComparison {
    /// Own time per frame of every stage either recording has, largest change first.
    public static func differences(
        base: FrameProfileSummary,
        other: FrameProfileSummary
    ) -> [FrameProfileDifference] {
        struct Key: Hashable {
            let path: String
            let lane: FrameProfileLane
        }
        var pairs: [Key: (base: Double, other: Double)] = [:]
        for row in base.rows {
            pairs[Key(path: row.path, lane: row.lane), default: (0, 0)].base = row.selfMS
        }
        for row in other.rows {
            pairs[Key(path: row.path, lane: row.lane), default: (0, 0)].other = row.selfMS
        }
        return pairs
            .map { key, value in
                FrameProfileDifference(
                    path: key.path, lane: key.lane, baseMS: value.base, otherMS: value.other
                )
            }
            .sorted { (abs($0.deltaMS), $1.path) > (abs($1.deltaMS), $0.path) }
    }
}
