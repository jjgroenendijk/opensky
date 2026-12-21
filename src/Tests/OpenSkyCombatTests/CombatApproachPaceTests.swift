// The approach on the way to the target: its two timers, and its radii after a wound
// (docs/skyrim/combat/approach.md).

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import simd
import Testing

@MainActor
struct CombatApproachPaceTests {
    private typealias Fixture = CombatBehaviorFixture

    /// An approach that asks for one path only, so every later pace comes from a timer.
    private static func machine(
        _ edit: (inout CombatBehaviorSettings) -> Void = { _ in }
    ) -> CombatBehaviorMachine {
        var settings = CombatAISettings.vanilla.applyingRanges(
            to: Fixture.neverCasting, tuning: nil
        )
        settings.commandIntervalSeconds = 100
        edit(&settings)
        return Fixture.machine(settings: settings)
    }

    private static func repaces(_ steps: [CombatBehaviorStep]) -> [CombatPace] {
        steps.filter { $0.repaces != nil }.compactMap(\.pace)
    }

    @Test func anApproachLooksAtItsPaceFourTimesASecond() {
        var machine = Self.machine()
        let far = Fixture.inputs(distance: 2000)
        #expect(machine.step(seconds: Fixture.step, inputs: far).pace == .sprint)
        let near = Fixture.inputs(distance: Fixture.reach + 200)
        #expect(Self.repaces(Fixture.run(&machine, seconds: 0.2, inputs: near)).isEmpty)
        let steps = Fixture.run(&machine, seconds: 0.1, inputs: near)
        #expect(Self.repaces(steps) == [.fastWalk])
        #expect(steps.allSatisfy { $0.command == nil })
        #expect(steps.compactMap(\.repaces) == [near.targetPosition])
        // The same pace is not asked for again.
        #expect(Self.repaces(Fixture.run(&machine, seconds: 1, inputs: near)).isEmpty)
    }

    @Test func inTheSlowBandItLooksTwentyTimesASecond() {
        var machine = Self.machine()
        _ = machine.step(seconds: Fixture.step, inputs: Fixture.inputs(distance: 300))
        _ = Fixture.run(
            &machine, seconds: 0.3, inputs: Fixture.inputs(distance: Fixture.reach + 48)
        )
        let closer = Fixture.inputs(distance: Fixture.reach + 24)
        let paces = Self.repaces(Fixture.run(&machine, seconds: 0.07, inputs: closer))
        #expect(paces.count == 1)
        #expect(paces.allSatisfy { $0.brakesHard })
    }

    @Test func aWoundGivesADefensiveFighterItsWideRadii() {
        var machine = Self.machine { settings in
            settings.advance?.offensive = 0
            settings.advance?.defensive = 1
            settings.fleeHealthFraction = 0
        }
        let distance = Fixture.reach + 400
        _ = machine.step(seconds: Fixture.step, inputs: Fixture.inputs(distance: distance))
        #expect(machine.advanceRadii(Fixture.inputs()).outer == 256)
        let hurt = Fixture.inputs(distance: distance, healthFraction: 0.8)
        _ = machine.step(seconds: Fixture.step, inputs: hurt)
        #expect(machine.advanceRadii(hurt).outer == 512)
        #expect(machine.approachPace(hurt) == .fastWalk)
        Fixture.run(&machine, seconds: 10.5, inputs: hurt)
        #expect(machine.advanceRadii(hurt).outer == 256)
    }
}
