// The Diagnostics page's frame profile group: the same switch as the Settings page,
// the newest recording, and its folder (docs/opensky/tools/frame-profiler.md).

import AppKit
import OpenSkyAgentAdapters
import OpenSkyFormatsCore
import OpenSkyGameData

extension DiagnosticsPageViewController {
    func configureProfileControls() {
        PanelComponents.configureCheckbox(
            profileCheckbox, target: self, action: #selector(profileChanged),
            identifier: "DiagnosticsFrameProfilerControl"
        )
        profileCheckbox.toolTip = "Record each frame's stage times while a game runs"
        PanelComponents.configureButton(
            profileButton, target: self, action: #selector(openRecordings),
            identifier: "DiagnosticsFrameProfileFolderControl"
        )
        profileButton.toolTip = "Show the newest frame profile recording in the Finder"
    }

    /// Read again each time, because the Settings page or a game may have changed it.
    func refreshFrameProfile() {
        profileCheckbox.state = Self.settings().bool(.frameProfiler) ? .on : .off
        let newest = Self.newestRecording()?.lastPathComponent ?? "none yet"
        profileLabel.stringValue = "Newest recording: \(newest)"
        profileLabel.toolTip = "Read one with: openskycli profile report <file>"
    }

    /// Folder names are UTC stamps, so the largest name is the newest recording.
    static func newestRecording() -> URL? {
        guard let folder = attempt({ try AgentFrameProfileAdapter.recordingsFolder() }) else {
            return nil
        }
        let names = attempt {
            try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        } ?? []
        return names.max().map { folder.appending(path: $0, directoryHint: .isDirectory) }
    }

    private static func settings() -> PlayerSettingsStore {
        PlayerSettingsStore(persistence: attempt { try PlayerSettingsFile.defaultFile() })
    }

    @objc private func profileChanged() {
        Self.settings().set(.frameProfiler, to: profileCheckbox.state == .on ? 1 : 0)
        NotificationCenter.default.post(name: FrameProfileSwitch.settingChanged, object: nil)
        refreshFrameProfile()
    }

    @objc private func openRecordings() {
        if let newest = Self.newestRecording() {
            NSWorkspace.shared.activateFileViewerSelecting([newest])
        } else if let folder = attempt({ try AgentFrameProfileAdapter.recordingsFolder() }) {
            let files = FileManager.default
            attempt { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
            NSWorkspace.shared.open(folder)
        }
    }
}
