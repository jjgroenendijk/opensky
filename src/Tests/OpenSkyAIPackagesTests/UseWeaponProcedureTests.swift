// The UseWeapon machine: barrages, their sizes and pauses, and its ends
// (docs/skyrim/ai/use-weapon-procedure.md).

@testable import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct UseWeaponProcedureTests {
    private static let target = PackageRuntimeFixture.key(0x900)
    private static let place = SIMD3<Float>(500, 0, 0)

    private static func machine(
        _ change: (inout WeaponBarrages) -> Void = { _ in }
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(
            kind: .useWeapon, center: place, destination: place, radius: 300
        )
        setup.targets = [target]
        setup.weaponUse = PackageWeaponUse(weapon: nil, target: nil)
        change(&setup.barrages)
        return PackageProcedureMachine(setup: setup)
    }

    private static let attack = PackageProcedureCommand.act(
        .useWeapon(PackageWeaponUse(weapon: nil, target: target))
    )

    /// The last attack of the last barrage, after which a staff leaves the hand.
    private static let lastAttack: PackageProcedureCommand = {
        var use = PackageWeaponUse(weapon: nil, target: target)
        use.isLast = true
        return .act(.useWeapon(use))
    }()

    @Test func itWalksToItsPlaceAndAsksUntilTheAttackCounts() {
        var machine = Self.machine()
        #expect(machine.start() == [.move(to: Self.place)])
        #expect(machine.hasReachedArea(SIMD3(700, 0, 0)))
        #expect(!machine.hasReachedArea(SIMD3(900, 0, 0)))
        #expect(machine.handle(.arrived) == [Self.lastAttack])
        #expect(machine.handle(.acted(.retry(afterSeconds: 0))).isEmpty)
        #expect(machine.handle(.tick(0.02)) == [Self.lastAttack])
        #expect(machine.handle(.acted(.done)).isEmpty)
        #expect(machine.state == .complete)
    }

    @Test func withoutABarrageItSucceedsBeforeTheFirstAttack() {
        var machine = Self.machine { $0.limit = 0 }
        _ = machine.start()
        #expect(machine.handle(.arrived).isEmpty)
        #expect(machine.state == .complete)
    }

    /// Two equal numbers give that size, and equal pauses give that time.
    @Test func aPauseFollowsEachBarrage() {
        var machine = Self.machine {
            $0.limit = 2
            $0.size = (2, 2)
            $0.pause = (1, 1)
        }
        _ = machine.start()
        _ = machine.handle(.arrived)
        #expect(machine.handle(.acted(.done)) == [Self.attack])
        #expect(machine.handle(.acted(.done)).isEmpty)
        #expect(machine.handle(.tick(0.5)).isEmpty)
        #expect(machine.handle(.tick(0.6)) == [Self.attack])
        #expect(machine.handle(.acted(.done)) == [Self.lastAttack])
        #expect(machine.handle(.acted(.done)).isEmpty)
        #expect(machine.state == .complete)
    }

    @Test func aSetupDiffersByEachBarrageInput() {
        let plain = Self.machine().setup
        #expect(plain == Self.machine().setup)
        #expect(plain != Self.machine { $0.neverEnds = true }.setup)
        #expect(plain != Self.machine { $0.limit = 2 }.setup)
        #expect(plain != Self.machine { $0.size = (1, 2) }.setup)
        #expect(plain != Self.machine { $0.pause = (0, 1) }.setup)
        #expect(Self.machine { $0.size = (1, 2) }.setup != Self.machine { $0.size = (1, 3) }.setup)
    }

    @Test func aBarrageStaysBelowItsMaximum() {
        for seed in 0 ..< 40 {
            var setup = Self.machine { $0.size = (2, 4) }.setup
            setup.seed = UInt64(seed)
            var machine = PackageProcedureMachine(setup: setup)
            _ = machine.start()
            _ = machine.handle(.arrived)
            #expect((2 ... 3).contains(machine.barrage.attacksLeft))
        }
    }

    @Test func itNeverEndsButFailsWithoutItsTarget() {
        var machine = Self.machine { $0.neverEnds = true }
        _ = machine.start()
        _ = machine.handle(.arrived)
        for _ in 0 ..< 5 {
            #expect(machine.handle(.acted(.done)) == [Self.attack])
        }
        _ = machine.handle(.acted(.failed))
        #expect(machine.state == .failed)
    }

    @Test func theInputsGiveTheSwitchesAndCounts() {
        var values: [Int8: Package.DataValue] = [
            0: .location(Package.Location(rawKind: 0, value: 0x701, radius: 100)),
            1: .target(Package.Target(rawKind: 2, value: 20, countOrDistance: 0)),
            2: .target(Package.Target(rawKind: 0, value: 0x702, countOrDistance: 0)),
            3: .boolean(true), 4: .boolean(false), 5: .boolean(true), 7: .boolean(true),
            9: .float(1), 10: .float(3), 11: .integer(4), 12: .integer(2), 13: .integer(5),
            14: .boolean(false), 17: .boolean(true)
        ]
        let leaf = PackageProcedureLeaf(
            node: 0, kind: .useWeapon, inputIndexes: (0 ..< 18).map { Int8($0) }
        )
        func setup() -> PackageProcedureSetup {
            PackageProcedureInputs(
                leaf: leaf, values: values, objectLists: [:], start: .zero, seed: 1
            ).build(resolver: Places()).setup
        }
        let first = setup()
        #expect(first.weaponUse?.options == [.alwaysHits, .dealsNoDamage, .hidesAttacker])
        #expect(first.weaponUse?.headtracks == true)
        #expect(first.barrages.limit == 4)
        #expect(first.barrages.size?.minimum == 2)
        #expect(first.barrages.size?.maximum == 5)
        #expect(first.barrages.pause == (1, 3))
        #expect(first.destination == Places.place, "it never walks to the target")
        values[14] = .boolean(true)
        values[0] = nil
        let second = setup()
        #expect(second.weaponUse?.options == [.alwaysHits, .dealsNoDamage])
        #expect(second.lacksPlace)
    }

    /// One place, and a target somewhere else.
    private struct Places: PackageInputResolving {
        static let place = SIMD3<Float>(100, 0, 0)

        func place(of location: Package.Location) -> PackagePlace? {
            PackagePlace(point: Self.place, radius: location.radius)
        }

        func reference(of _: Package.Target) -> ReferenceKey? {
            UseWeaponProcedureTests.target
        }

        func position(of _: ReferenceKey) -> SIMD3<Float>? {
            SIMD3(900, 0, 0)
        }

        func patrolPath(from _: Package.Target) -> [SIMD3<Float>]? {
            nil
        }

        func seat(in _: ReferenceKey, animation _: UInt16) -> PackageSeat? {
            nil
        }
    }
}
