// The phone's audio session: how the app uses sound, and when the sound must start again.

import AVFAudio
import OpenSkyFormatsCore
import OpenSkyPlay
import UIKit

final class PhoneAudioSession {
    private weak var run: GameRun?
    private var watches: [Task<Void, Never>] = []

    init(run: GameRun) {
        self.run = run
        Self.activate()
        watch(AVAudioSession.interruptionNotification) { [weak self] in
            guard $0 == AVAudioSession.InterruptionType.ended.rawValue else { return }
            self?.restart()
        }
        watch(.AVAudioEngineConfigurationChange) { [weak self] _ in self?.restart() }
        watch(AVAudioSession.mediaServicesWereResetNotification) { [weak self] _ in
            self?.restart()
        }
    }

    func stop() {
        watches.forEach { $0.cancel() }
        watches = []
    }

    /// The sound follows the phone's silent mode, as in other games, and stops other music.
    /// Call it before the sound engine starts, which takes the output format from the session.
    static func activate() {
        attempt {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.soloAmbient, mode: .default)
            try session.setActive(true)
        }
    }

    private func restart() {
        guard UIApplication.shared.applicationState != .background else { return }
        Self.activate()
        run?.restartAudio()
    }

    /// Hands over the kind of interruption, which only that notification has.
    private func watch(
        _ name: Notification.Name, perform action: @escaping (UInt?) -> Void
    ) {
        watches.append(Task {
            let kinds = NotificationCenter.default.notifications(named: name)
                .map { $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt }
            for await kind in kinds {
                action(kind)
            }
        })
    }
}
