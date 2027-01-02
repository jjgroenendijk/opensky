// What the launch arguments ask for, so a Mac can measure and check the game on a phone
// over `devicectl` (docs/opensky/tools/iphone-checks.md). Without arguments it does nothing.

import Foundation
import OpenSkyAgentAdapters
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyPlay
import OpenSkyWorld
import OpenSkyWorldInterface

final class PhoneLaunchRequest {
    /// `--start title`, `--start opening`, `--start normal`, or a place such as
    /// `cell:WhiterunBanneredMare`.
    static let startArgument = "--start"
    static let continueArgument = "--continue"
    /// `--script "20 inventory; 24 tap 0.3 0.5"`: seconds after the first frame, then a step.
    static let scriptArgument = "--script"
    /// Writes the device's Metal features and memory use while the game runs.
    static let reportArgument = "--device-report"
    /// Keeps the full load on a hot phone, to measure what lowering it changes.
    static let fullLoadArgument = "--full-load"

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky", category: "PhoneLaunch"
    )

    let choice: PhoneGame.Choice?
    let benchmark: BenchmarkRequest?
    let script: PhoneScript
    /// A benchmark measures the settings it names, so the heat must not change them.
    let followsHeat: Bool
    private let writesReport: Bool
    private var report: DeviceReport?

    init(_ arguments: [String] = CommandLine.arguments) {
        func value(_ name: String) -> String? {
            guard
                let index = arguments.firstIndex(of: name), index + 1 < arguments.count
            else { return nil }
            return arguments[index + 1]
        }
        let benchmark = attempt { try BenchmarkRequest.fromAppArguments(arguments) }
        self.benchmark = benchmark
        if let slot = value(Self.continueArgument) {
            choice = .save(slot: slot)
        } else if let start = value(Self.startArgument) {
            choice = switch start {
            case "title": .titleScreen
            case "opening": .newGame
            default: LaunchStart(storedValue: start).map { .place($0) }
            }
        } else {
            choice = benchmark == nil ? nil : .place(.normal)
        }
        script = PhoneScript(value(Self.scriptArgument) ?? "")
        writesReport = arguments.contains(Self.reportArgument)
        followsHeat = benchmark == nil && !arguments.contains(Self.fullLoadArgument)
        if let benchmark {
            attempt { try PlayerSettingsOverrides.set(benchmark.settingOverrides()) }
        }
    }

    func attach(to run: GameRun) {
        if writesReport {
            report = DeviceReport(run: run)
        }
        guard let benchmark else { return }
        run.onSessionStart = { run in
            if benchmark.muted {
                run.muteOutput()
            }
            guard let tour = run.benchmarkWorld else { return }
            tour.reportsAppStart = true
            tour.onFinish = { result in
                let folder = result.folder.path(percentEncoded: false)
                Self.logger.info("benchmark result: \(folder, privacy: .public)")
            }
            attempt { try tour.start(benchmark) }
        }
    }
}
