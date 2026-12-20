// `profile report` and `profile compare`: print the stages a frame profile recording spent
// its main-thread and GPU time in (docs/opensky/tools/frame-profiler.md).

import Foundation
import OpenSkyCLIArguments
import OpenSkyDiagnostics

enum ProfileCommand {
    static func report(arguments: ProfileArguments.Report) throws {
        let reader = try open(arguments.recording)
        let filter = try filter(arguments.filter)
        let facts = try reader.facts()
        print("recording: \(reader.url.path(percentEncoded: false))")
        if let started = facts["started"] {
            print("started: \(started), app \(facts["app"] ?? "?")")
        }
        let summary = try reader.summary(filter)
        for line in FrameProfileReportText.summary(summary, top: arguments.filter.top) {
            print(line)
        }
        let spans = try FrameProfileReportText.questSpans(reader.questSpans())
        if !spans.isEmpty {
            print("")
            spans.forEach { print($0) }
        }
    }

    static func compare(arguments: ProfileArguments.Compare) throws {
        let filter = try filter(arguments.filter)
        let base = try open(arguments.base).summary(filter)
        let other = try open(arguments.other).summary(filter)
        let lines = FrameProfileReportText.comparison(
            base: base, other: other, top: arguments.filter.top
        )
        lines.forEach { print($0) }
    }

    private static func open(_ path: String) throws -> FrameProfileReader {
        do {
            return try FrameProfileReader(url: URL(filePath: path))
        } catch {
            throw CLIError.failure(error.description)
        }
    }

    private static func filter(_ options: ProfileFilterOptions) throws -> FrameProfileFilter {
        try FrameProfileFilter(
            frames: options.frameRange, quest: options.quest, questStage: options.questStage
        )
    }
}
