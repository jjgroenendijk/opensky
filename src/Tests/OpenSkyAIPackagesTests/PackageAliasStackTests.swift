// Alias packages run ahead of the actor's own, a patrol walks its whole path, a held
// package reports which quest its locations name, and its preferred speed sets the
// gait. Synthetic records only.

import Foundation
@testable import OpenSkyAIPackages
@testable import OpenSkyConditions
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageAliasStackTests {
    private static let actorKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x500)
    private static let quest = FormID(0x900)

    private func runtime() throws -> ActorPackageRuntime {
        let own = try PackageRuntimeFixture.package(id: 0x101, editorID: "Own")
        let alias = try PackageRuntimeFixture.package(id: 0x102, editorID: "Alias")
        let actor = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x101])
        let store = PackageStore(
            packages: [own, alias],
            actorTemplates: ActorTemplateResolver(actors: [0x600: actor], leveledActors: [:])
        )
        var runtime = ActorPackageRuntime(store: store, conditionFunctions: .standard)
        try runtime.register(actor: Self.actorKey, base: actor.formID)
        runtime.advance(clock: GameClock(hour: 9)) { _ in ConditionContext() }
        return runtime
    }

    @Test func anAliasPackageRunsAheadOfTheActorsOwn() throws {
        var runtime = try runtime()
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x101))
        #expect(runtime.hold(for: Self.actorKey) == nil)

        let stack = PackageAliasStack(packages: [FormID(0x102)], quest: Self.quest)
        runtime.setAliasStack(stack, actor: Self.actorKey, clock: GameClock(hour: 9)) {
            ConditionContext()
        }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x102))
        #expect(runtime.hold(for: Self.actorKey) == PackageHold(aliasQuest: Self.quest))

        runtime.setAliasStack(nil, actor: Self.actorKey, clock: GameClock(hour: 9)) {
            ConditionContext()
        }
        #expect(runtime.currentPackage(for: Self.actorKey)?.package.formID == FormID(0x101))
    }

    @Test func aPatrolWalksEveryPointThenFinishes() {
        let points: [SIMD3<Float>] = [[1, 0, 0], [2, 0, 0], [3, 0, 0]]
        var patrol = PackageProcedureMachine(
            kind: .patrol, center: .zero, destination: points[0], radius: 0,
            path: Array(points.dropFirst()), seed: 1
        )
        #expect(patrol.start() == [.move(to: points[0])])
        #expect(patrol.handle(.arrived) == [.move(to: points[1])])
        #expect(patrol.handle(.arrived) == [.move(to: points[2])])
        #expect(patrol.handle(.arrived).isEmpty)
        #expect(patrol.state == .complete)
    }

    /// The markers of a repeatable patrol with a chain of three, in the order it walks them.
    private static func order(
        _ walks: Int, leadsBackTo: SIMD3<Float>? = nil, near start: SIMD3<Float>? = nil
    ) -> [Float] {
        let points: [SIMD3<Float>] = [[1, 0, 0], [2, 0, 0], [3, 0, 0]]
        let base = PackageLeafSetup(setup: PackageProcedureSetup(kind: .patrol, center: .zero))
        var setup = PackageProcedureInputs.patrolSetup(
            base, walk: points, flags: [true, start != nil, false, false], start: start ?? .zero
        ).setup
        var last = PatrolMarker(point: points[2], radius: 0, asksFacing: false)
        last.leadsBackTo = leadsBackTo
        setup.noteMarkers([last])
        var patrol = PackageProcedureMachine(setup: setup)
        var commands = patrol.start()
        for _ in 1 ..< walks {
            commands += patrol.handle(.arrived)
        }
        #expect(patrol.state == .moving, "it never succeeds")
        return commands.compactMap { command in
            if case let .move(point) = command { point.x } else { nil }
        }
    }

    @Test func aRepeatablePatrolWalksAnOpenChainThereAndBack() {
        #expect(Self.order(8) == [1, 2, 3, 2, 1, 2, 3, 2])
    }

    /// The marker before the one that the chain leads back to is walked once.
    @Test func aRepeatablePatrolGoesOnWhereItsChainLeads() {
        #expect(Self.order(7, leadsBackTo: [2, 0, 0]) == [1, 2, 3, 2, 3, 2, 3])
        #expect(Self.order(5, leadsBackTo: [1, 0, 0]) == [1, 2, 3, 1, 2])
    }

    @Test func aRepeatablePatrolStartsAtItsNearestMarker() {
        #expect(Self.order(5, near: [2.2, 0, 0]) == [2, 3, 2, 1, 2])
    }

    @Test func aOnePointRepeatablePatrolStillEnds() {
        var patrol = PackageProcedureMachine(
            kind: .patrol, center: .zero, destination: [1, 0, 0], radius: 0,
            repeats: true, seed: 1
        )
        _ = patrol.start()
        #expect(patrol.handle(.arrived).isEmpty)
        #expect(patrol.state == .complete)
    }

    @Test func startAtNearestBeginsAtTheClosestMarker() {
        let points: [SIMD3<Float>] = [[0, 0, 0], [100, 0, 0], [200, 0, 0]]
        let near: SIMD3<Float> = [110, 0, 0]
        #expect(PackageProcedureInputs.nearest(of: points, to: near) == 1)
        #expect(PackageProcedureInputs.nearest(of: [], to: near) == 0)
        let base = PackageLeafSetup(setup: PackageProcedureSetup(kind: .patrol, center: .zero))
        let plain = PackageProcedureInputs.patrolSetup(
            base, walk: points, flags: [false, true, false, false], start: near
        ).setup
        #expect(plain.destination == points[1], "a plain patrol drops the marker before it")
        #expect(plain.path == [points[2]])
    }

    /// A sit package walks to its seat, then sits and is done.
    @Test func aSitPackageSitsOnArrival() {
        var sit = PackageProcedureMachine(
            kind: .sit, center: .zero, destination: [5, 0, 0], radius: 0, seed: 1
        )
        #expect(sit.start() == [.move(to: [5, 0, 0])])
        #expect(sit.handle(.arrived) == [.sit])
        #expect(sit.state == .seated)
    }

    @Test func thePreferredSpeedFlagSetsTheGait() {
        func general(
            _ speed: Package.PreferredSpeed, flags: Package.GeneralFlags = .usesPreferredSpeed
        ) -> Package.GeneralData {
            Package.GeneralData(
                flags: flags, kind: .package, interruptOverride: 0,
                preferredSpeed: speed, interruptFlags: 0
            )
        }
        #expect(PackageOverrideExecution.gait(of: general(.run)) == .run)
        #expect(PackageOverrideExecution.gait(of: general(.jog)) == .run)
        #expect(PackageOverrideExecution.gait(of: general(.walk)) == .walk)
        #expect(PackageOverrideExecution.gait(of: general(.fastWalk)) == .walk)
        #expect(PackageOverrideExecution.gait(of: general(.run, flags: [])) == nil)
        #expect(PackageOverrideExecution.walkRunBlend(of: general(.fastWalk)) == 0.15)
        #expect(PackageOverrideExecution.walkRunBlend(of: general(.jog)) == 0.65)
        #expect(PackageOverrideExecution.walkRunBlend(of: general(.run)) == nil)
        #expect(PackageOverrideExecution.walkRunBlend(of: general(.jog, flags: [])) == nil)
        let sneaking = Package.GeneralFlags(rawValue: 0x0002_0000)
        #expect(PackageOverrideExecution.gait(of: general(.run, flags: sneaking)) == .sneak)
        #expect(PackageOverrideExecution.gait(
            of: general(.run, flags: sneaking.union(.usesPreferredSpeed))
        ) == .sneak)
    }
}
