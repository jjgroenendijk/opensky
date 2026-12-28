// A scene of a loaded save gives the actors of its done actions their packages back.

@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
import OpenSkyDialogueInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyWorldState
import Testing

@MainActor
struct SceneLoadTests {
    private let speaker = DialogueRuntimeFixture.speakerKey

    /// The package lies on its actor until the last phase of the action, so a load in between
    /// gives it again once the actor is there. The action stays done.
    @Test func aLoadGivesADoneActionsActorItsPackageBack() throws {
        let driver = try SceneDriver(SceneFixture.packageScene(walkEndPhase: 1))
        driver.host.packageDone = true
        try driver.start()
        _ = try driver.run(until: .phaseStarted(1))
        load(driver)

        driver.host.isSimulated = false
        try driver.tick()
        #expect(driver.host.running.isEmpty)
        driver.host.isSimulated = true
        let steps = try driver.frames(1)[0]
        #expect(driver.host.running[speaker] == [FormID(SceneFixture.walkPackage)])
        #expect(!steps.contains(.actionStarted(0)))

        driver.host.dropPackages()
        try driver.tick()
        #expect(driver.host.running.isEmpty, "only a load gives it again")
    }

    @Test func aLoadGivesNoPackageOfAPastPhase() throws {
        let driver = try SceneDriver(SceneFixture.packageScene())
        driver.host.packageDone = true
        try driver.start()
        _ = try driver.run(until: .phaseStarted(1))
        load(driver)
        try driver.tick()
        #expect(driver.host.running.isEmpty)
    }

    private func load(_ driver: SceneDriver) {
        for key in driver.store.sortedDirtyKeys() {
            guard let scene = driver.store.component(SceneRuntimeState.self, for: key)
            else { continue }
            driver.store.set(scene.rebased(to: driver.now), for: key)
        }
        driver.host.dropPackages()
    }
}
