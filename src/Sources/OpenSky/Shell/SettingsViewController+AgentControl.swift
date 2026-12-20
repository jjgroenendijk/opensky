// The "Agent control" switch opens the socket `openskycli game` talks to
// (docs/opensky/tools/agent-control.md); "Developer console" lets the console key open the console
// window (docs/opensky/tools/game-console.md); "Record frame profile" records each frame's stage
// times
// (docs/opensky/tools/frame-profiler.md). Developer tooling, so it shows with "Show details".

import AppKit
import OpenSkyGameData

extension SettingsViewController {
    func makeAgentControlGroup() -> NSView {
        PanelComponents.configureCheckbox(
            agentControlCheckbox, target: self, action: #selector(agentControlChanged),
            identifier: "SettingsAgentControlControl"
        )
        agentControlCheckbox.toolTip = "Let openskycli game inspect and drive this app"
        PanelComponents.configureCheckbox(
            developerConsoleCheckbox, target: self, action: #selector(developerConsoleChanged),
            identifier: "SettingsDeveloperConsoleControl"
        )
        developerConsoleCheckbox.toolTip =
            "The console key (`) opens a window that runs console and openskycli commands"
        PanelComponents.configureCheckbox(
            frameProfilerCheckbox, target: self, action: #selector(frameProfilerChanged),
            identifier: "SettingsFrameProfilerControl"
        )
        frameProfilerCheckbox.toolTip =
            "Record each frame's stage times to ~/Library/Logs/OpenSky/frame-profile"
        return layout.detail(layout.group("Developer", [
            layout.toggle(agentControlCheckbox), layout.toggle(developerConsoleCheckbox),
            layout.toggle(frameProfilerCheckbox)
        ]))
    }

    func refreshAgentControl() {
        agentControlCheckbox.state = playerSettings().bool(.agentControl) ? .on : .off
        developerConsoleCheckbox.state = playerSettings().bool(.developerConsole) ? .on : .off
        frameProfilerCheckbox.state = playerSettings().bool(.frameProfiler) ? .on : .off
    }

    @objc func frameProfilerChanged() {
        playerSettings().set(.frameProfiler, to: frameProfilerCheckbox.state == .on ? 1 : 0)
        NotificationCenter.default.post(name: FrameProfileSwitch.settingChanged, object: nil)
    }

    @objc func developerConsoleChanged() {
        playerSettings().set(.developerConsole, to: developerConsoleCheckbox.state == .on ? 1 : 0)
    }

    @objc func agentControlChanged() {
        playerSettings().set(.agentControl, to: agentControlCheckbox.state == .on ? 1 : 0)
        NotificationCenter.default.post(name: AgentControlHost.settingChanged, object: nil)
    }
}
