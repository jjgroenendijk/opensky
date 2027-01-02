// Follows the heat of the phone and the low power mode, and lowers the game's load with them.

import Foundation
import OpenSkyGameData
import OpenSkyPlay

final class PhoneLoadWatch {
    private weak var run: GameRun?
    private var watches: [Task<Void, Never>] = []

    init(run: GameRun) {
        self.run = run
        update()
        watch(ProcessInfo.thermalStateDidChangeNotification)
        watch(.NSProcessInfoPowerStateDidChange)
    }

    func stop() {
        watches.forEach { $0.cancel() }
        watches = []
    }

    private func update() {
        let phone = ProcessInfo.processInfo
        run?.relieve(LoadRelief(
            heat: phone.thermalState, savesPower: phone.isLowPowerModeEnabled
        ))
    }

    private func watch(_ name: Notification.Name) {
        watches.append(Task { [weak self] in
            let changes = NotificationCenter.default.notifications(named: name).map { _ in () }
            for await _ in changes {
                self?.update()
            }
        })
    }
}
