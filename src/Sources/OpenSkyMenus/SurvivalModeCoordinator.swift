// Keeps the Survival Mode menu row and the plugin's globals in step. The globals, which
// the save keeps, hold the answer. Before the scripts run each frame it gives a launch's
// answer to an open prompt, or copies the session's choice into the menu row. See
// docs/skyrim/progression/survival-mode.md.

import Foundation
public import OpenSkyGameData

/// The plugin's globals in the running session. The app answers it.
public protocol SurvivalModeWorld: AnyObject {
    /// Nil when no loaded plugin defines the global.
    func survivalGlobal(_ editorID: String) -> Float?
    func setSurvivalGlobal(_ value: Float, editorID: String)
}

public final class SurvivalModeCoordinator {
    public let store: PlayerSettingsStore
    private weak let world: any SurvivalModeWorld?
    /// From `OPENSKY_SURVIVAL_MODE`; answers the prompt for this run.
    public var forcedAnswer: SurvivalModeAnswer?
    public private(set) var lastStep = SurvivalModeCore.Step.none

    public init(
        store: PlayerSettingsStore, world: any SurvivalModeWorld?,
        forcedAnswer: SurvivalModeAnswer? = SurvivalModeAnswer.forced()
    ) {
        self.store = store
        self.world = world
        self.forcedAnswer = forcedAnswer
        store.observe { [weak self] id in
            if id == .survivalMode {
                self?.applySetting()
            }
        }
    }

    public var answer: SurvivalModeAnswer {
        forcedAnswer ?? .ask
    }

    public var globals: SurvivalModeGlobals? {
        guard
            let world,
            let prompted = world.survivalGlobal(SurvivalModeCore.promptedEditorID),
            let toggle = world.survivalGlobal(SurvivalModeCore.toggleEditorID)
        else { return nil }
        return SurvivalModeGlobals(
            prompted: prompted != 0, toggle: toggle == 1,
            enabled: world.survivalGlobal(SurvivalModeCore.enabledEditorID) ?? 0 != 0,
            canBeEnabled: SurvivalModeCore.canBeEnabled(world)
        )
    }

    public func tick() {
        guard let globals else { return }
        let step = SurvivalModeCore.step(
            globals: globals, answer: answer, setting: store.bool(.survivalMode)
        )
        switch step {
        case .none:
            return
        case let .answer(on):
            write(on)
        case let .mirror(on):
            store.set(.survivalMode, to: on ? 1 : 0)
        }
        lastStep = step
    }

    /// A choice made in the menu writes the toggle alone. A mirrored value equals the toggle,
    /// so it writes nothing back.
    private func applySetting() {
        guard let globals else { return }
        let on = store.bool(.survivalMode)
        if globals.toggle != on {
            writeToggle(on)
        }
    }

    private func writeToggle(_ on: Bool) {
        world?.setSurvivalGlobal(on ? 1 : 0, editorID: SurvivalModeCore.toggleEditorID)
    }

    /// What a press of Yes or No in the plugin's prompt writes.
    private func write(_ on: Bool) {
        writeToggle(on)
        world?.setSurvivalGlobal(1, editorID: SurvivalModeCore.promptedEditorID)
    }
}
