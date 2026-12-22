// The Survival Mode answer: what is written to the plugin's globals, and when the
// menu row follows the session instead.

@testable import OpenSkyGameData
@testable import OpenSkyMenus
import Testing

final class FakeSurvivalWorld: SurvivalModeWorld {
    var values: [String: Float] = [
        SurvivalModeCore.promptedEditorID: 0, SurvivalModeCore.toggleEditorID: 0,
        SurvivalModeCore.enabledEditorID: 0, SurvivalModeCore.canBeEnabledEditorID: 0
    ]
    var writes: [String] = []

    func survivalGlobal(_ editorID: String) -> Float? {
        values[editorID]
    }

    func setSurvivalGlobal(_ value: Float, editorID: String) {
        values[editorID] = value
        writes.append("\(editorID)=\(Int(value))")
    }
}

struct SurvivalModeCoordinatorTests {
    private let unanswered = SurvivalModeGlobals(
        prompted: false, toggle: false, enabled: false, canBeEnabled: true
    )

    @Test func onlyALaunchAnswersAnOpenQuestion() {
        #expect(SurvivalModeCore.step(globals: unanswered, answer: .on, setting: true)
            == .answer(true))
        #expect(SurvivalModeCore.step(globals: unanswered, answer: .off, setting: false)
            == .answer(false))
        #expect(SurvivalModeCore.step(globals: unanswered, answer: .ask, setting: false) == .none)
        #expect(SurvivalModeCore.step(globals: unanswered, answer: .ask, setting: true)
            == .mirror(false))
    }

    @Test func anAnsweredQuestionMovesTheRowToTheSessionsChoice() {
        var answered = unanswered
        answered.prompted = true
        answered.toggle = true
        #expect(SurvivalModeCore.step(globals: answered, answer: .off, setting: false)
            == .mirror(true))
        #expect(SurvivalModeCore.step(globals: answered, answer: .ask, setting: true) == .none)
    }

    @Test func theEnvironmentPicksTheAnswer() {
        #expect(SurvivalModeAnswer.forced(environment: ["OPENSKY_SURVIVAL_MODE": "OFF"]) == .off)
        #expect(SurvivalModeAnswer.forced(environment: ["OPENSKY_SURVIVAL_MODE": "maybe"]) == nil)
        #expect(SurvivalModeAnswer.forced(environment: [:]) == nil)
    }

    @Test @MainActor
    func aTickWritesWhatPressingNoWrites() {
        let world = FakeSurvivalWorld()
        let store = PlayerSettingsStore(persistence: nil)
        let coordinator = SurvivalModeCoordinator(store: store, world: world, forcedAnswer: .off)
        coordinator.tick()
        #expect(world.writes == ["Survival_ModeToggle=0", "Survival_PlayerHasBeenPrompted=1"])
        coordinator.tick()
        #expect(world.writes.count == 2)
    }

    @Test @MainActor
    func aNewGameLeavesTheQuestionToThePlugin() {
        let world = FakeSurvivalWorld()
        let store = PlayerSettingsStore(persistence: nil)
        // The row still shows the last session's answer.
        store.set(.survivalMode, to: 1)
        let coordinator = SurvivalModeCoordinator(store: store, world: world, forcedAnswer: nil)
        coordinator.tick()
        #expect(!store.bool(.survivalMode))
        #expect(world.writes.isEmpty)
        world.values[SurvivalModeCore.promptedEditorID] = 1
        world.values[SurvivalModeCore.toggleEditorID] = 1
        coordinator.tick()
        #expect(store.bool(.survivalMode))
        #expect(world.writes.isEmpty)
    }

    @Test @MainActor
    func aForcedAnswerIsShownInTheRow() {
        let world = FakeSurvivalWorld()
        let store = PlayerSettingsStore(persistence: nil)
        let coordinator = SurvivalModeCoordinator(store: store, world: world, forcedAnswer: .on)
        coordinator.tick()
        #expect(world.values[SurvivalModeCore.toggleEditorID] == 1)
        #expect(world.values[SurvivalModeCore.promptedEditorID] == 1)
        #expect(coordinator.survivalModeSnapshot.lines.first == "Answer: on (launch option)")
        coordinator.tick()
        #expect(store.bool(.survivalMode))
    }

    @Test @MainActor
    func changingTheSettingTurnsTheModeOnOrOff() {
        let world = FakeSurvivalWorld()
        let store = PlayerSettingsStore(persistence: nil)
        let coordinator = SurvivalModeCoordinator(store: store, world: world, forcedAnswer: nil)
        coordinator.setSurvivalMode(true)
        #expect(world.values[SurvivalModeCore.toggleEditorID] == 1)
        coordinator.setSurvivalMode(false)
        #expect(world.writes == ["Survival_ModeToggle=1", "Survival_ModeToggle=0"])
    }

    /// The row is on only while the toggle's global is exactly 1.
    @Test @MainActor
    func anyOtherToggleValueCountsAsOff() {
        let world = FakeSurvivalWorld()
        let coordinator = SurvivalModeCoordinator(
            store: PlayerSettingsStore(persistence: nil), world: world, forcedAnswer: nil
        )
        world.values[SurvivalModeCore.toggleEditorID] = 2
        #expect(coordinator.globals?.toggle == false)
        world.values[SurvivalModeCore.toggleEditorID] = 1
        #expect(coordinator.globals?.toggle == true)
    }

    @Test @MainActor
    func withoutThePluginNothingIsWritten() {
        let world = FakeSurvivalWorld()
        world.values = [:]
        let store = PlayerSettingsStore(persistence: nil)
        let coordinator = SurvivalModeCoordinator(store: store, world: world, forcedAnswer: .on)
        coordinator.tick()
        coordinator.setSurvivalMode(true)
        #expect(world.writes.isEmpty)
        #expect(coordinator.survivalModeSnapshot.lines == [
            "Answer: on (launch option)",
            "Plugin: not loaded"
        ])
    }
}
