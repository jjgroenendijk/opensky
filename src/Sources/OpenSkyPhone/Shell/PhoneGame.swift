// What the app does now: the start screen, a world load, or a running game. Each start
// loads the world again and gets its own `GameRun`, as on the Mac.

import Foundation
import Observation
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyPlay
import OpenSkyWorld
import OpenSkyWorldInterface

@Observable
final class PhoneGame {
    enum Phase {
        case start, loading
        case playing(GameRun)
    }

    enum Choice: Equatable {
        case titleScreen, newGame
        case place(LaunchStart)
        case save(slot: String)
    }

    private(set) var phase = Phase.start
    private(set) var timeline = WorldLoadTimeline()
    /// Why the last start ended, shown on the start screen.
    private(set) var message: String?
    /// The folder of the game that runs now.
    @ObservationIgnored private(set) var installURL: URL?

    /// The stage times of the last load on this phone.
    @ObservationIgnored private(set) var stageSeconds: [WorldLoadStage: Double] = [:]

    @ObservationIgnored private let context = GameLaunchContext()
    @ObservationIgnored private let loader = WorldLoader()
    @ObservationIgnored let request = PhoneLaunchRequest()
    @ObservationIgnored private var hasUsedRequest = false

    func start(_ choice: Choice, files: CopiedGameFiles) {
        guard case .start = phase else { return }
        message = nil
        installURL = files.installURL
        timeline = WorldLoadTimeline()
        stageSeconds = Self.savedStageSeconds
        phase = .loading
        context.resolve {
            GameDataRoot(installURL: files.installURL, dataURL: files.dataURL, source: .copied)
        }
        context.benchmarkLoadPhases = request.benchmark == nil ? nil : LoadPhaseRecorder()
        context.load(
            with: loader,
            onUpdate: { [weak self] timeline, _ in self?.timeline = timeline },
            completion: { [weak self] in self?.play(choice) }
        )
    }

    /// A start the launch arguments ask for, once: a benchmark tour or a chosen place.
    func startFromArguments(files: CopiedGameFiles) {
        guard !hasUsedRequest, let choice = request.choice else { return }
        hasUsedRequest = true
        start(choice, files: files)
    }

    func cancelLoad() {
        loader.cancel()
        phase = .start
    }

    /// The game ended, from its own menu or because it could not start.
    func end(message: String? = nil) {
        self.message = message
        phase = .start
    }

    private static let stageSecondsKey = "loadStageSeconds"

    private static var savedStageSeconds: [WorldLoadStage: Double] {
        let saved = UserDefaults.standard.dictionary(forKey: stageSecondsKey) as? [String: Double]
        return Dictionary(uniqueKeysWithValues: (saved ?? [:]).compactMap { name, seconds in
            WorldLoadStage(rawValue: name).map { ($0, seconds) }
        })
    }

    private func play(_ choice: Choice) {
        let seconds = timeline.seconds.map { ($0.key.rawValue, $0.value) }
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: seconds), forKey: Self.stageSecondsKey
        )
        let run = switch choice {
        case .titleScreen: context.makeRun(atTitleScreen: true)
        case .newGame: context.makeRun(startsOpening: true)
        case let .place(start):
            context.makeRun(
                newGame: start == .normal ? nil : LaunchPreferences.savedNewGame(at: start)
            )
        case let .save(slot): context.makeRun(continueSlot: slot)
        }
        request.attach(to: run)
        phase = .playing(run)
    }
}
