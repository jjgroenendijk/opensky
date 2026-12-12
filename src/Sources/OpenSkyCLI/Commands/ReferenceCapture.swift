// `reference capture`: one run folder under `.logs/reference/` with both captures, their
// difference, the batch file of the view, and a report (`ReferenceComparisonCapture`).
// `reference shot`: the Windows game window alone. `reference listen`: its sound alone.

import Foundation
import OpenSkyAgentControl
import OpenSkyCLIArguments
import OpenSkyPreview
import OpenSkyReference

enum ReferenceCapture {
    static func capture(arguments: ReferenceArguments.Capture) throws {
        let prefix = try ReferenceCommand.readyPrefix()
        let options = GameCommandOptions(arguments.game)
        let frame = ReferenceWindowFrame(
            x: 0, y: 0, width: arguments.window.width, height: arguments.window.height
        )
        let run = try ReferenceComparisonRun(directory: RunDirectory.create("reference"))
        let view = try ReferenceCommand.runningView(options)
        try ReferenceConsoleBatch.write(
            view, toggles: arguments.batch.toggles,
            to: [run.batchFile, prefix.batchFile(named: ReferenceConsoleBatch.defaultName)]
        )
        let report: ReferenceComparisonReport
        do {
            report = try ReferenceComparisonCapture.capture(into: run, view: view, frame: frame) {
                try captureOpenSky(to: $0, frame: frame, options: options)
            }
        } catch let error as ReferenceCaptureError {
            throw CLIError.failure(error.localizedDescription)
        }
        print("[INFO] \(report.summary)")
        print("[INFO] Run folder: \(run.directory.path(percentEncoded: false))")
    }

    /// `reference shot`: the Windows game window alone, at the window size, for a check over
    /// time or a sweep.
    static func shot(arguments: ReferenceArguments.Shot) throws {
        let url = try arguments.out.map { URL(filePath: $0) }
            ?? RunDirectory.create("reference-shot").appending(path: "reference.png")
        let frame = ReferenceWindowFrame(
            x: 0, y: 0, width: arguments.window.width, height: arguments.window.height
        )
        do {
            try ReferenceComparisonCapture.shot(to: url, frame: frame)
        } catch let error as ReferenceCaptureError {
            throw CLIError.failure(error.localizedDescription)
        }
        print("[INFO] Wrote \(url.path(percentEncoded: false))")
    }

    /// `reference listen`: the Windows game's sound alone, to time when it plays a sound.
    static func listen(arguments: ReferenceArguments.Listen) async throws {
        let url = try arguments.out.map { URL(filePath: $0) }
            ?? RunDirectory.create("reference-listen").appending(path: "reference.wav")
        do {
            try await ReferenceAudioCapture.record(seconds: arguments.seconds, to: url)
        } catch let error as ReferenceAudioCaptureError {
            throw CLIError.failure(error.localizedDescription)
        }
        print("[INFO] Wrote \(url.path(percentEncoded: false))")
    }

    private static func captureOpenSky(
        to url: URL, frame: ReferenceWindowFrame, options: GameCommandOptions
    ) throws {
        let session = try GameCommand.connect(options)
        let args: [String: AgentJSON] = [
            "out": .string(url.path(percentEncoded: false)),
            "size": .string("\(frame.width)x\(frame.height)"), "worldOnly": .bool(true)
        ]
        let reply: AgentReply
        do {
            reply = try session.call("screenshot", args: args, timeout: options.timeout ?? 60)
        } catch {
            throw CLIError.failure("\(error.code.rawValue): \(error.message)")
        }
        guard reply.ok else {
            throw CLIError.failure(reply.error?.message ?? "the OpenSky screenshot failed")
        }
    }
}
