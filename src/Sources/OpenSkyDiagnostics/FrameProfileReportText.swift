// The text `openskycli profile report` and `profile compare` print.

import Foundation
import OpenSkyFormatsCore

nonisolated public enum FrameProfileReportText {
    public static func summary(_ summary: FrameProfileSummary, top: Int) -> [String] {
        var lines = [header(summary)]
        guard summary.frameCount > 0 else { return lines }
        lines.append("")
        lines.append("main thread, top \(top) stages by own time (ms per frame):")
        lines.append(stageHeading)
        lines += summary.top(.main, count: top).map(stageLine)
        let gpu = summary.top(.gpu, count: top)
        if !gpu.isEmpty {
            lines.append("")
            lines.append("gpu passes (ms per frame, a few frames late):")
            lines.append(stageHeading)
            lines += gpu.map(stageLine)
        }
        return lines
    }

    public static func questSpans(_ spans: [FrameProfileQuestSpan]) -> [String] {
        guard !spans.isEmpty else { return [] }
        var lines = ["main quest stages:", "  quest            stage   frames         cpu ms"]
        for span in spans {
            let quest = (span.quest ?? "-").padding(toLength: 16, withPad: " ", startingAt: 0)
            let stage = span.stage.map(String.init) ?? "-"
            lines.append(
                "  \(quest) \(pad(stage, 5)) \(pad("\(span.firstFrame)-\(span.lastFrame)", 14))"
                    + " \(number(span.averageCPUMS, width: 8))"
            )
        }
        return lines
    }

    public static func comparison(
        base: FrameProfileSummary,
        other: FrameProfileSummary,
        top: Int
    ) -> [String] {
        var lines = ["base:  " + header(base), "other: " + header(other), ""]
        lines.append("largest changes in own time (ms per frame):")
        lines.append("      base     other     delta  lane  stage")
        for difference in FrameProfileComparison.differences(base: base, other: other)
            .prefix(top)
        {
            lines.append(
                "  \(number(difference.baseMS, width: 8))  \(number(difference.otherMS, width: 8))"
                    + "  \(signed(difference.deltaMS))  \(pad(difference.lane.rawValue, 4))"
                    + "  \(difference.path)"
            )
        }
        return lines
    }

    static func header(_ summary: FrameProfileSummary) -> String {
        var parts = ["\(summary.frameCount) frames"]
        if let frame = summary.frameMS {
            parts.append(
                "frame \(fixed(frame.mean)) ms (p50 \(fixed(frame.p50)), p95 \(fixed(frame.p95)),"
                    + " max \(fixed(frame.max)))"
            )
        }
        if let cpu = summary.cpuMS {
            parts.append("cpu \(fixed(cpu.mean)) ms")
        }
        if let gpu = summary.gpuMS {
            parts.append("gpu \(fixed(gpu.mean)) ms")
        }
        return parts.joined(separator: " | ")
    }

    private static let stageHeading = "       own     total   calls   share  stage"

    private static func stageLine(_ row: FrameProfileStageRow) -> String {
        "  \(number(row.selfMS, width: 8))  \(number(row.totalMS, width: 8))"
            + "  \(pad(fixed(row.callsPerFrame, digits: 1), 6))"
            + "  \(pad(fixed(row.share * 100, digits: 1) + "%", 6))  \(row.path)"
    }

    private static func fixed(_ value: Double, digits: Int = 2) -> String {
        value.formatted(
            .number.precision(.fractionLength(digits)).grouping(.never)
                .locale(Locale(identifier: "en_US_POSIX"))
        )
    }

    private static func number(_ value: Double, width: Int) -> String {
        pad(fixed(value, digits: 3), width)
    }

    private static func signed(_ value: Double) -> String {
        pad((value >= 0 ? "+" : "") + fixed(value, digits: 3), 8)
    }

    /// Right-aligns `text` in `width` columns.
    private static func pad(_ text: String, _ width: Int) -> String {
        String(repeating: " ", count: max(0, width - text.count)) + text
    }
}
