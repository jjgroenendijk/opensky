// Package selection and bounded procedure machines over synthetic records and
// synthetic navmesh geometry. No game data is embedded.

import Foundation
@testable import OpenSkyAIPackages
import OpenSkyCells
@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldConditions
import OpenSkyWorldFixtures
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageRuntimeTests {
    private static let actorKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x500)
    private static let conditionKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x700)

    @Test func firstScheduledTrueConditionWinsAndEnableFlipReevaluates() throws {
        let scheduled = try PackageRuntimeFixture.package(
            id: 0x100,
            editorID: "Scheduled",
            schedule: PackageFixture.scheduleValue(hour: 8, duration: 240),
            condition: ConditionEvaluatorFixture.field(
                comparisonValue: Float(1).bitPattern,
                functionIndex: 35,
                runOn: 2,
                reference: 0x700
            )
        )
        var runtime = try Self.runtime(first: scheduled, fallback: "Fallback")

        runtime.advance(clock: GameClock(hour: 9)) { _ in
            tryContext(enableState: .disabled)
        }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x100))
        let scheduledReadout = try #require(runtime.readouts().first)
        #expect(scheduledReadout.editorID == "Scheduled")
        #expect(scheduledReadout.schedule?.hour == 8)

        runtime.forceReevaluate(
            actor: Self.actorKey,
            clock: GameClock(hour: 9),
            context: tryContext(enableState: .enabled)
        )
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x101))

        runtime.forceReevaluate(
            actor: Self.actorKey,
            clock: GameClock(hour: 12),
            context: tryContext(enableState: .disabled)
        )
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x101))
    }

    @Test func boundedAndOnDemandEvaluationDoNotPollEveryAdvance() throws {
        let actor = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x100])
        let store = try PackageStore(
            packages: [PackageRuntimeFixture.package(id: 0x100, editorID: "Always")],
            actorTemplates: ActorTemplateResolver(actors: [0x600: actor], leveledActors: [:])
        )
        var changes = 0
        var runtime = ActorPackageRuntime(store: store, conditionFunctions: .standard)
        runtime.onSelectionChanged = { _ in changes += 1 }
        try runtime.register(actor: Self.actorKey, base: actor.formID)
        runtime.advance(clock: GameClock(hour: 9)) { _ in ConditionContext() }
        runtime.advance(clock: GameClock(hour: 9.1)) { _ in
            Issue.record("context should not be requested before the bounded interval")
            return ConditionContext()
        }
        #expect(changes == 1)
        runtime.forceReevaluate(
            actor: Self.actorKey,
            clock: GameClock(hour: 9.1),
            context: ConditionContext()
        )
        #expect(changes == 1)
    }

    /// A condition can change between hours, as a quest stage does. A loaded actor sees it
    /// 15 real seconds after its last pick, though the game clock moved only 5 minutes.
    @Test func aLoadedActorPicksAgainAfterFifteenRealSeconds() throws {
        let held = try PackageRuntimeFixture.package(
            id: 0x100,
            editorID: "HoldWhileDisabled",
            condition: ConditionEvaluatorFixture.field(
                comparisonValue: Float(1).bitPattern, functionIndex: 35, runOn: 2, reference: 0x700
            )
        )
        var runtime = try Self.runtime(first: held, fallback: "Patrol")
        runtime.advance(clock: GameClock(hour: 9)) { _ in tryContext(enableState: .disabled) }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x100))

        runtime.advance(clock: GameClock(hour: 9.05), frameSeconds: 14) { _ in
            tryContext(enableState: .enabled)
        }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x100))
        runtime.advance(clock: GameClock(hour: 9.08), frameSeconds: 1) { _ in
            tryContext(enableState: .enabled)
        }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x101))
    }

    /// Inside one whole hour the clock alone gives no pick, and the first moment of another
    /// hour does, also when the clock moves back.
    @Test func theClockGivesAPickOnlyInAnotherWholeHour() throws {
        let late = try PackageRuntimeFixture.package(
            id: 0x100, editorID: "Late",
            schedule: PackageFixture.scheduleValue(hour: 9, duration: 120)
        )
        var runtime = try Self.runtime(first: late, fallback: "Fallback")
        runtime.advance(clock: GameClock(hour: 8.2)) { _ in ConditionContext() }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x101))
        runtime.advance(clock: GameClock(hour: 8.9)) { _ in
            Issue.record("no pick inside one game hour")
            return ConditionContext()
        }
        runtime.advance(clock: GameClock(hour: 9)) { _ in ConditionContext() }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x100))
        runtime.advance(clock: GameClock(hour: 8.95)) { _ in ConditionContext() }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x101))
    }

    /// A suspended speaker must not walk off mid-sentence, and on release it
    /// gets the package the schedule names now, not the one it had.
    @Test func suspensionHoldsSelectionAndReleaseReselects() throws {
        let morning = try PackageRuntimeFixture.package(
            id: 0x100,
            editorID: "Morning",
            schedule: PackageFixture.scheduleValue(hour: 8, duration: 240)
        )
        let fallback = try PackageRuntimeFixture.package(id: 0x101, editorID: "Fallback")
        let actor = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x100, 0x101])
        let store = PackageStore(
            packages: [morning, fallback],
            actorTemplates: ActorTemplateResolver(actors: [0x600: actor], leveledActors: [:])
        )
        var runtime = ActorPackageRuntime(store: store, conditionFunctions: .standard)
        try runtime.register(actor: Self.actorKey, base: actor.formID)
        runtime.advance(clock: GameClock(hour: 9)) { _ in ConditionContext() }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x100))

        runtime.setSuspended(true, actor: Self.actorKey)
        #expect(runtime.isSuspended(Self.actorKey))
        #expect(runtime.readouts().first?.isSuspended == true)
        // The morning package's window has closed while the conversation ran,
        // and a suspended actor is not asked about it.
        runtime.advance(clock: GameClock(hour: 13)) { _ in
            Issue.record("a suspended actor must not be re-evaluated")
            return ConditionContext()
        }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x100))

        runtime.setSuspended(false, actor: Self.actorKey)
        runtime.forceReevaluate(
            actor: Self.actorKey, clock: GameClock(hour: 13), context: ConditionContext()
        )
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x101))
        #expect(runtime.readouts().first?.isSuspended == false)
    }

    @Test func packageAndActorTemplateChainsResolveOrReportCycles() throws {
        let procedureTemplate = try PackageRuntimeFixture.package(
            id: 0x200,
            editorID: "Sleep",
            procedureNames: ["Sleep"]
        )
        let concrete = try PackageRuntimeFixture.package(
            id: 0x100,
            editorID: "Bedtime",
            template: 0x200
        )
        let templateActor = try PackageRuntimeFixture.actorBase(id: 0x601, packages: [0x100])
        let actor = try PackageRuntimeFixture.actorBase(
            id: 0x600,
            templateFlags: 0x20,
            template: 0x601,
            packages: [0x999]
        )
        let resolver = ActorTemplateResolver(
            actors: [0x600: actor, 0x601: templateActor],
            leveledActors: [:]
        )
        let store = PackageStore(packages: [concrete, procedureTemplate], actorTemplates: resolver)
        #expect(try store.packageStack(for: actor.formID).value == [FormID(0x100)])
        let resolved = try store.resolve(FormID(0x100))
        #expect(resolved.templateChain == [FormID(0x100), FormID(0x200)])
        #expect(resolved.procedure == .sleep)

        let first = try PackageRuntimeFixture.package(id: 0x300, template: 0x301)
        let second = try PackageRuntimeFixture.package(id: 0x301, template: 0x300)
        let cyclic = PackageStore(packages: [first, second], actorTemplates: resolver)
        #expect(throws: PackageResolveError.templateCycle([
            FormID(0x300), FormID(0x301), FormID(0x300)
        ])) {
            _ = try cyclic.resolve(FormID(0x300))
        }
    }

    @Test func procedureMachinesAreDeterministicAndFeedSyntheticNavmesh() throws {
        let destination = SIMD3<Float>(19, 19, 0)
        var travel = PackageProcedureMachine(
            kind: .travel,
            center: .zero,
            destination: destination,
            radius: 0,
            seed: 1
        )
        #expect(travel.start() == [.move(to: destination)])

        let mesh = try NavigationRuntimeFixture.grid(id: 0x900, columns: 2, rows: 2)
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)),
            navmeshes: [mesh]
        ))
        let path = graph.findPath(NavigationPathQuery(
            start: SIMD3(1, 1, 0),
            target: destination,
            capsuleRadius: 1,
            projectionRadius: 3
        ))
        #expect(path.path != nil)
        #expect(travel.handle(.arrived).isEmpty)
        #expect(travel.state == .complete)

        var eat = PackageProcedureMachine(
            kind: .eat, center: .zero, destination: destination, radius: 0, seed: 2
        )
        #expect(eat.start() == [.move(to: destination)])
        #expect(eat.handle(.arrived) == [.playLoop(.eat)])
        #expect(eat.state == .looping(.eat))
        // Sleep lies down in its bed the way Sit takes its chair.
        var bed = PackageProcedureMachine(
            kind: .sleep, center: .zero, destination: destination, radius: 0, seed: 2
        )
        #expect(bed.start() == [.move(to: destination)])
        #expect(bed.handle(.arrived) == [.sit])
        #expect(bed.state == .seated)

        for kind in [PackageProcedureKind.wander, .sandbox] {
            var first = PackageProcedureMachine(
                kind: kind, center: .zero, radius: 10, seed: 42
            )
            var second = PackageProcedureMachine(
                kind: kind, center: .zero, radius: 10, seed: 42
            )
            #expect(first.start() == second.start())
            #expect(first.handle(.arrived).isEmpty)
        }
        var wander = PackageProcedureMachine(kind: .wander, center: .zero, radius: 10, seed: 42)
        _ = wander.start()
        _ = wander.handle(.arrived)
        #expect(!wander.handle(.tick(1)).isEmpty)
    }

    @Test func waitHoldsInPlace() {
        var wait = PackageProcedureMachine(kind: .wait, center: .zero, radius: 0, seed: 3)
        #expect(wait.start().isEmpty)
        #expect(wait.handle(.tick(60)).isEmpty)
        #expect(wait.state == .waiting)
    }

    /// An actor whose stack is `first`, then a package 0x101 with no condition.
    private static func runtime(first: Package, fallback: String) throws -> ActorPackageRuntime {
        let second = try PackageRuntimeFixture.package(id: 0x101, editorID: fallback)
        let actor = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x100, 0x101])
        let store = PackageStore(
            packages: [first, second],
            actorTemplates: ActorTemplateResolver(actors: [0x600: actor], leveledActors: [:])
        )
        var runtime = ActorPackageRuntime(store: store, conditionFunctions: .standard)
        try runtime.register(actor: actorKey, base: actor.formID)
        return runtime
    }

    private func tryContext(enableState: ReferenceEnableState) -> ConditionContext {
        ConditionContext(
            referenceEnable: ReferenceEnableResolution(states: [
                Self.conditionKey: enableState
            ]),
            references: (try? ConditionEvaluatorFixture.references([
                (formID: 0x700, base: 0x800)
            ])) ?? .empty
        )
    }
}

extension NavigationPathResult {
    fileprivate var path: NavigationPath? {
        guard case let .path(path) = self else { return nil }
        return path
    }
}
