// What each procedure does after its walk gave up
// (docs/skyrim/ai/package-schedules.md#a-walk-whose-path-fails).

@testable import OpenSkyAIPackages
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

struct FailedWalkTests {
    private static let place = SIMD3<Float>(500, 0, 0)
    private static let charge = PackageRuntimeFixture.key(0x900)

    private static func machine(
        _ kind: PackageProcedureKind, _ change: (inout PackageProcedureSetup) -> Void = { _ in }
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: kind, center: place, radius: 300)
        change(&setup)
        return PackageProcedureMachine(setup: setup)
    }

    @Test(arguments: [PackageProcedureKind.travel, .sleep, .sit])
    func aBlockedWaitComesBeforeTheSameWalk(kind: PackageProcedureKind) {
        var machine = Self.machine(kind)
        #expect(machine.start() == [.move(to: Self.place)])
        for hours in [10.0, 20.0] {
            #expect(machine.handle(.movementFailed).isEmpty)
            #expect(machine.isBlocked)
            #expect(machine.handle(.clock(hours: hours)).isEmpty)
            #expect(machine.handle(.tick(60)).isEmpty, "only the game clock ends the wait")
            #expect(machine.handle(.clock(hours: hours + 0.019)).isEmpty)
            #expect(machine.handle(.clock(hours: hours + 0.021)) == [.move(to: Self.place)])
        }
        #expect(machine.handle(.clock(hours: 30)).isEmpty, "a walk goes on")
        #expect(AIPackageReadout.procedureStateText(for: machine).contains("moving"))
    }

    @Test func aWanderOutsideItsAreaAsksForTheSameWalk() throws {
        var machine = Self.machine(.wander)
        let walk = try #require(machine.start().first)
        _ = machine.handle(.movementFailed)
        #expect(machine.handle(.clock(hours: 10, feet: .zero)) == [walk])
        _ = machine.handle(.movementFailed)
        #expect(machine.handle(.clock(hours: 10, feet: Self.place)).isEmpty)
        #expect(machine.handle(.tick(PackageProcedureMachine.wanderIdleSeconds)) != [walk])
        #expect(machine.state == .moving)
    }

    @Test func anEscortAsksAgainOneSecondAfterItsLastRequest() {
        var machine = Self.machine(.escort) {
            $0.watched = Self.charge
            $0.far = 300
        }
        let near = PackageSenses(actor: .zero, watched: .zero)
        _ = machine.start()
        _ = machine.handle(.tick(0.75))
        #expect(machine.handle(.movementFailed).isEmpty)
        #expect(machine.handle(.sensed(near)).isEmpty)
        _ = machine.handle(.tick(0.25))
        #expect(machine.handle(.sensed(near)) == [.move(to: Self.place)])
    }

    @Test func anEscortWithoutAChargeAsksAgainToo() {
        var machine = Self.machine(.escort)
        _ = machine.start()
        _ = machine.handle(.movementFailed)
        #expect(machine.handle(.tick(0.5)).isEmpty)
        #expect(machine.handle(.tick(0.5)) == [.move(to: Self.place)])
    }

    @Test func aFleeAsksAgainAtOnce() {
        var away = Self.machine(.flee) {
            $0.watched = Self.charge
            $0.far = 1000
            $0.flag = true
        }
        let senses = PackageSenses(actor: .zero, watched: SIMD3(100, 0, 0))
        _ = away.start()
        let run = away.handle(.sensed(senses))
        #expect(!run.isEmpty)
        #expect(away.handle(.movementFailed).isEmpty)
        #expect(away.handle(.sensed(senses)) == run)

        var toPlace = Self.machine(.flee)
        let walk = toPlace.start()
        _ = toPlace.handle(.movementFailed)
        #expect(toPlace.handle(.tick(0.1)) == walk)
    }

    @Test func aUseIdleMarkerFails() {
        var machine = Self.machine(.useIdleMarker)
        _ = machine.start()
        _ = machine.handle(.movementFailed)
        #expect(machine.state == .failed)
    }
}
