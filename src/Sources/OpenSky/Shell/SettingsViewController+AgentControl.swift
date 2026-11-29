// The "Agent control" switch opens the socket `openskycli game` talks to
// (docs/tools/agent-control.md); "Developer console" lets the console key open the console
// window (docs/tools/game-console.md). Developer tooling, so it shows with "Show details".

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
        return layout.detail(layout.group("Developer", [
            layout.toggle(agentControlCheckbox), layout.toggle(developerConsoleCheckbox)
        ]))
    }

    func refreshAgentControl() {
        agentControlCheckbox.state = playerSettings().bool(.agentControl) ? .on : .off
        developerConsoleCheckbox.state = playerSettings().bool(.developerConsole) ? .on : .off
    }

    @objc func developerConsoleChanged() {
        playerSettings().set(.developerConsole, to: developerConsoleCheckbox.state == .on ? 1 : 0)
    }

    @objc func agentControlChanged() {
        playerSettings().set(.agentControl, to: agentControlCheckbox.state == .on ? 1 : 0)
        NotificationCenter.default.post(name: AgentControlHost.settingChanged, object: nil)
    }
}
