// The Scripts readout over a fake world: crosshair targeting, pause and step,
// and the no-VM readout. Every fixture is built in code.

@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ScriptCoordinatorTests {
    private let world = FakeScriptWorld()

    @Test func withoutAVMThePanelReadsEmpty() {
        let coordinator = ScriptCoordinator(world: world)
        #expect(coordinator.scriptsSnapshot == .empty)
        coordinator.setScriptsPaused(true)
        coordinator.stepScripts(ticks: 3)
    }

    @Test func crosshairTargetsTheResidentReference() throws {
        let (coordinator, _) = try whole()
        world.crosshairReference = FormID(1)
        world.residentKeys = [FormID(1): Self.key(1)]
        let snapshot = coordinator.scriptsSnapshot
        #expect(snapshot.targetDescription == Self.key(1).description)
        #expect(snapshot.targetScripts == ["ascript"])
    }

    /// An unresolved FormID still shows as itself.
    @Test func unresolvedCrosshairShowsTheBareFormID() throws {
        let (coordinator, _) = try whole()
        world.crosshairReference = FormID(9)
        let snapshot = coordinator.scriptsSnapshot
        #expect(snapshot.targetDescription == FormID(9).description)
        #expect(snapshot.targetScripts.isEmpty)
    }

    @Test func noCrosshairNamesNoTarget() throws {
        let (coordinator, _) = try whole()
        #expect(coordinator.scriptsSnapshot.targetDescription == nil)
        #expect(coordinator.scriptsSnapshot.instanceCount == 2)
    }

    @Test func pauseFreezesOnlyTheVMAndStepsStillRun() throws {
        let (coordinator, runtime) = try whole()
        coordinator.setScriptsPaused(true)
        #expect(runtime.isPaused)
        #expect(coordinator.scriptsSnapshot.isPaused)
        coordinator.stepScripts(ticks: 2)
        #expect(runtime.scheduler.tickCount == 2)
    }

    @Test func pausedAdvanceRunsNothing() throws {
        let (coordinator, runtime) = try whole()
        coordinator.setScriptsPaused(true)
        coordinator.advance(delta: 1)
        #expect(runtime.scheduler.tickCount == 0)
    }

    /// The 36 s of waits behind the opening titles: at 60 frames a second each frame adds
    /// 16 ms, so they take 37.5 s.
    @Test func theScriptClockLosesTheFractionsOfAMillisecond() throws {
        let (coordinator, runtime) = try whole()
        var frames = 0
        while runtime.scheduler.tickCount < 36 * 30, frames < 3000 {
            coordinator.advance(delta: 1 / 60)
            frames += 1
        }
        #expect((2250 ... 2251).contains(frames))
    }

    /// A second of real time while Slow Time runs the world at a tenth.
    @Test func aSlowedWorldLeavesTheScriptClockAlone() throws {
        let (coordinator, runtime) = try whole()
        for _ in 0 ..< 50 {
            coordinator.advance(delta: 0.002, realTime: 0.02)
        }
        #expect((29 ... 30).contains(runtime.scheduler.tickCount))
    }

    /// Menu time follows the same clock, which only `WaitMenuMode` counts.
    @Test func menuTimeRunsOnTheSameClock() throws {
        let (coordinator, runtime) = try whole()
        for _ in 0 ..< 251 {
            coordinator.advanceMenuTime(delta: 1 / 60)
        }
        #expect(runtime.scheduler.menuAwareTickCount == 120)
        #expect(runtime.scheduler.tickCount == 0)
    }

    /// The VM's registry owns the bridge, so the initializer closes the loop with a
    /// weak link from the bridge back to the VM.
    @Test func theInitializerLinksTheBridgeToTheVM() throws {
        let runtime = try PapyrusWorldFixture.twoInstanceWorld(probe: PapyrusWorldProbeDispatch())
        let bridge = PapyrusWorldStateBridge(worldState: WorldStateStore())
        let coordinator = ScriptCoordinator(world: world, runtime: runtime, bridge: bridge)
        #expect(bridge.world === runtime)
        #expect(coordinator.bridge === bridge)
    }

    @Test func aRestReachesTheRegisteredInstance() throws {
        let fixture = try PapyrusNativeReferenceFixture.make(events: [
            ("OnSleepStart", PapyrusWorldFixture.probeBody(note: "start")),
            ("OnSleepStop", PapyrusWorldFixture.probeBody(note: "stop"))
        ])
        let runtime = fixture.session.world
        let coordinator = ScriptCoordinator(
            world: world, runtime: runtime, bridge: fixture.session.bridge
        )
        runtime.sleepListeners.insert(
            PapyrusInstanceKey(reference: fixture.key, scriptName: "Lever")
        )
        coordinator.reportSleepStart(start: 1, end: 1.25)
        coordinator.reportSleepStop(interrupted: false)
        PapyrusWorldFixture.drain(runtime)
        #expect(fixture.session.dispatch.notes == ["start", "stop"])
    }

    private func whole() throws -> (ScriptCoordinator, PapyrusWorldRuntime) {
        let runtime = try PapyrusWorldFixture.twoInstanceWorld(probe: PapyrusWorldProbeDispatch())
        return (ScriptCoordinator(world: world, runtime: runtime, bridge: nil), runtime)
    }

    private static func key(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: PapyrusWorldFixture.pluginName, objectID: objectID)
    }
}

private final class FakeScriptWorld: ScriptWorld {
    var crosshairReference: FormID?
    var residentKeys: [FormID: ReferenceKey] = [:]
    var gameClock: GameClock?
    var playerLocation: ResolvedFormID??
    var playerPlacements = 0

    func actorLocations() -> [ReferenceKey: ResolvedFormID?] {
        [:]
    }

    func location(ofCell _: CellSceneLocation, worldspace _: String?) -> ResolvedFormID?? {
        nil
    }

    func referenceKey(formID: FormID) -> ReferenceKey? {
        residentKeys[formID]
    }
}
