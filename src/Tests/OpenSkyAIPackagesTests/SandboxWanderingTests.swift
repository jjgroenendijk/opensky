// A Wandering activity walks more than once, and an actor that wandered goes on after the walk
// back to the centre (docs/skyrim/ai/sandbox.md#wandering).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct SandboxWanderingTests {
    /// The machine at the end of its first wander walk.
    private static func wanderer(
        ownEnergy: Float = 50, wanders: Bool = true, seed: UInt64 = 7
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 500)
        var sandbox = PackageSandboxSetup(settings: .vanilla, start: .zero)
        sandbox.ownEnergy = ownEnergy
        sandbox.wanders = wanders
        setup.sandbox = sandbox
        setup.seed = seed
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        _ = machine.handle(.activitiesOffered([]))
        _ = machine.handle(.arrived)
        return machine
    }

    /// The wait is at most (100 - Energy) / 2 seconds, and the activity's clock runs on.
    @Test func theActorWalksAgainAfterEachWait() throws {
        for seed in UInt64(1) ... 20 {
            var machine = Self.wanderer(ownEnergy: 60, seed: seed)
            let wait = try #require(machine.sandbox.wander?.secondsLeft)
            #expect((0 ... 20).contains(wait))
            _ = machine.handle(.clock(hours: 10, feet: [400, 0, 0]))
            let left = machine.sandbox.hoursLeft
            let commands = machine.handle(.tick(wait + 0.01))
            #expect(commands.first?.isMove == true)
            #expect(machine.state == .moving)
            _ = machine.handle(.clock(hours: 10.05))
            #expect(machine.sandbox.hoursLeft < left)
            #expect(machine.handle(.arrived).isEmpty)
            #expect(machine.state == .sandboxing(.wandering))
        }
    }

    @Test func aWalkGoesTowardsTheCentreWithin45Degrees() {
        var machine = Self.wanderer()
        machine.sandbox.feet = [400, 0, 0]
        for _ in 0 ..< 100 {
            let step = machine.nextSandboxWanderPoint() - SIMD3(400, 0, 0)
            #expect(simd_length(step) <= 500.01)
            #expect(step.x <= 0)
            #expect(abs(step.y) <= -step.x + 0.01)
        }
    }

    /// The hours can run out during a walk.
    @Test func theActivityEndsDuringAWalk() {
        var machine = Self.wanderer(ownEnergy: 100)
        _ = machine.handle(.clock(hours: 10))
        #expect(machine.handle(.tick(0.1)).first?.isMove == true)
        let commands = machine.handle(.clock(hours: 100))
        #expect(commands == [
            .stop, .endActivity(.wandering), .seekActivities(machine.seatRequest)
        ])
        #expect(machine.sandbox.wander == nil)
    }

    @Test func aFailedWalkGoesOnWithTheSameActivity() {
        var machine = Self.wanderer(ownEnergy: 100)
        let wander = machine.sandbox.wander
        _ = machine.handle(.tick(0.1))
        #expect(machine.handle(.movementFailed).isEmpty)
        #expect(machine.state == .sandboxing(.wandering))
        #expect(machine.sandbox.wander?.length == wander?.length)
    }

    @Test func anActorThatMayNotWanderStands() {
        var machine = Self.wanderer(ownEnergy: 100, wanders: false)
        #expect(machine.state == .sandboxing(.wandering))
        #expect(machine.handle(.tick(100)).isEmpty)
    }

    /// It picks again at once. Its wandering starts inside, with no wait before a walk.
    @Test func anActorOutsideThatPicksWanderingWalksBackFirst() {
        var machine = Self.wanderer(ownEnergy: 0)
        _ = machine.handle(.clock(hours: 10))
        let left = machine.handle(.placed([2000, 0, 0], actor: .zero))
        #expect(left == [.endActivity(.wandering), .seekActivities(machine.seatRequest)])
        #expect(machine.handle(.activitiesOffered([])) == [.move(to: [2000, 0, 0])])
        let length = machine.sandbox.wander?.length
        #expect(machine.handle(.clock(hours: 50)).isEmpty, "the walk back has no clock")
        #expect(machine.handle(.arrived) == [.stop])
        #expect(machine.state == .sandboxing(.wandering))
        #expect(machine.sandbox.hoursLeft == length)
        #expect(machine.handle(.tick(0.1)).first?.isMove == true)
    }

    /// An actor that comes from outside had no activity, so it picks one on arrival.
    @Test func anActorFromOutsidePicksAtOnceOnArrival() {
        var setup = PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 500)
        setup.sandbox = PackageSandboxSetup(settings: .vanilla, start: [2000, 0, 0])
        var machine = PackageProcedureMachine(setup: setup)
        #expect(machine.start() == [.move(to: .zero)])
        #expect(!machine.isBackAtCentre([600, 0, 0]))
        #expect(machine.isBackAtCentre([490, 0, 0]))
        #expect(machine.handle(.arrived) == [.stop, .seekActivities(machine.seatRequest)])
    }
}
