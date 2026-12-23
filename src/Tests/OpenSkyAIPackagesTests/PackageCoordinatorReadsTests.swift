// What the package coordinator reads from the runtime, a running procedure, and the
// world: combat, situations, the running place, and the sandbox area. Synthetic records.

@testable import OpenSkyAIPackages
@testable import OpenSkyConditions
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageCoordinatorReadsTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x500)
    private static let clock = GameClock(hour: 9)
    private static let combatList = FormID(0x701)

    private func runtime(overrideByte: UInt8 = 4) throws -> ActorPackageRuntime {
        let packages = try [
            PackageRuntimeFixture.package(id: 0x101, editorID: "Own"),
            PackageRuntimeFixture.package(
                id: 0x103, editorID: "CombatOverride", interruptOverride: overrideByte
            )
        ]
        let fields = PackageRuntimeFixture.formIDField("ECOR", Self.combatList.rawValue)
        let base = try PackageRuntimeFixture.actorBase(
            id: 0x600, packages: [0x101], extraFields: fields
        )
        let store = PackageStore(
            packages: packages,
            actorTemplates: ActorTemplateResolver(actors: [0x600: base], leveledActors: [:]),
            formLists: [Self.combatList: [FormID(0x103)]]
        )
        var runtime = ActorPackageRuntime(store: store, conditionFunctions: .standard)
        try runtime.register(actor: Self.actor, base: base.formID)
        runtime.advance(clock: Self.clock) { _ in ConditionContext() }
        return runtime
    }

    @Test func aCombatSituationMakesTheActorIgnoreCombatPackages() throws {
        var runtime = try runtime()
        #expect(!runtime.ignoresCombat(Self.actor))
        runtime.setSituations(
            ([Self.actor], [Self.actor: .combat]),
            execution: { _ in nil }, clock: Self.clock, context: { ConditionContext() }
        )
        #expect(runtime.currentPackage(for: Self.actor)?.package.formID == FormID(0x103))
        #expect(runtime.ignoresCombat(Self.actor))
    }

    /// Only interrupt override 4 sets Ignore Combat on an override package's running copy.
    @Test func anOverridePackageWithoutTheCombatByteDoesNotIgnoreCombat() throws {
        var runtime = try runtime(overrideByte: 0)
        runtime.setSituations(
            ([Self.actor], [Self.actor: .combat]),
            execution: { _ in nil }, clock: Self.clock, context: { ConditionContext() }
        )
        #expect(runtime.currentPackage(for: Self.actor)?.package.formID == FormID(0x103))
        #expect(!runtime.ignoresCombat(Self.actor))
    }

    @Test func aFinishedTreeReadsAsDoneUntilThePackageChanges() throws {
        var runtime = try runtime()
        let step = { (runtime: ActorPackageRuntime) in
            runtime.conditionResolution { _, _ in false }.facts(of: Self.actor)??.step
        }
        #expect(step(runtime) == .running)
        runtime.setFinished(true, actor: Self.actor)
        #expect(step(runtime) == .done)
        runtime.setSituations(
            ([Self.actor], [Self.actor: .combat]),
            execution: { _ in nil }, clock: Self.clock, context: { ConditionContext() }
        )
        #expect(step(runtime) == .running)
    }

    @Test func anExecutionThatRunsNothingHasNoPlaceSeatOrLeader() throws {
        let package = try #require(try runtime().currentPackage(for: Self.actor))
        let execution = PackageOverrideExecution(package: package)
        #expect(!execution.isWarning)
        #expect(execution.runningPlace == nil)
        #expect(execution.sandboxMachine == nil)
        #expect(execution.seat(of: 0) == nil)
        #expect(!execution.follows(.player))
        #expect(FakePackageWorld().firstLocation(of: package, actor: Self.actor) == nil)
    }

    @Test func aSandboxSearchesItsOwnCylinder() {
        var setup = PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 500)
        setup.sandbox = PackageSandboxSetup(settings: .vanilla, start: .zero)
        let machine = PackageProcedureMachine(setup: setup)
        #expect(!machine.follows)
        let area = machine.idleArea(defaults: .vanilla)
        #expect(area.radius == 500)
        #expect(!area.allowsMarkers, "the sandbox picks its marker first")
        let follow = PackageProcedureMachine(
            setup: PackageProcedureSetup(kind: .follow, center: .zero, radius: 100)
        )
        #expect(follow.follows)
    }
}
