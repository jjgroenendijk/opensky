// The combat machine's choices that read the game's settings: walking inside the advance
// radius, keeping the weapon in use, and a flying actor's stages
// (docs/skyrim/combat/behavior.md#game-settings).

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import simd
import Testing

@MainActor
struct CombatGameSettingsBehaviorTests {
    private typealias Fixture = CombatBehaviorFixture

    private static func engaged(
        _ settings: CombatBehaviorSettings, inputs: CombatBehaviorInputs
    ) -> CombatBehaviorMachine {
        var machine = Fixture.machine(settings: settings)
        _ = machine.step(seconds: Fixture.step, inputs: inputs)
        return machine
    }

    @Test func anApproachSlowsDownInsideTheWalkRadius() {
        var settings = Fixture.unblocking
        settings.walkRadius = 256
        settings.slowdownDistance = 96
        var far = Self.engaged(settings, inputs: Fixture.inputs(distance: 1000))
        #expect(far.phase == .approaching)
        let running = Fixture.run(&far, seconds: 1, inputs: Fixture.inputs(distance: 1000))
        #expect(running.contains { $0.command != nil && $0.pace == .sprint })
        let slower = Fixture.run(&far, seconds: 1, inputs: Fixture.inputs(distance: 300))
        #expect(slower.contains { $0.command != nil && $0.pace == .fastWalk })
    }

    @Test func theWeaponInUseHoldsPastTheStrikingDistance() {
        var settings = Fixture.unblocking
        settings.weaponRangeHoldMult = 1.25
        let striking = Fixture.reach - settings.reachSlack
        var machine = Self.engaged(settings, inputs: Fixture.inputs())
        Fixture.run(&machine, until: { $0.phase == .spacing }, inputs: Fixture.inputs())
        _ = machine.step(seconds: Fixture.step, inputs: Fixture.inputs(distance: striking * 1.2))
        #expect(machine.phase == .spacing)
        _ = machine.step(seconds: Fixture.step, inputs: Fixture.inputs(distance: striking * 1.3))
        #expect(machine.phase == .approaching)
    }

    @Test func aFlyingActorCirclesAndDoesNotSwingInTheAir() {
        let settings = Fixture.unblocking
        var inputs = Fixture.inputs()
        inputs.flies = true
        var machine = Self.engaged(settings, inputs: inputs)
        let air = Fixture.run(&machine, seconds: 3, inputs: inputs)
        #expect(machine.flight.stage == .air)
        #expect(air.allSatisfy { !$0.startedAttack })
        let orbit = air.compactMap { $0.command?.destination }.last ?? .zero
        #expect(abs(simd_length(orbit) - settings.flight.orbitDistance) < 1)
        Fixture.run(&machine, until: { $0.flight.stage != .air }, inputs: inputs)
        #expect(machine.flight.stage != .air)
    }
}

struct CombatGameSettingsMappingTests {
    @Test func theStylePicksTheRadiiBetweenTheThreeSettings() {
        let radii = CombatRadii(low: 128, mid: 256, high: 512)
        #expect(radii.radius(at: 0) == 128)
        #expect(radii.radius(at: 0.5) == 256)
        #expect(radii.radius(at: 1) == 512)
        #expect(radii.radius(at: 0.75) == 384)
        #expect(radii.radius(at: 4) == 512)
        #expect(radii.radius(at: .nan) == 256)
    }

    @Test func theNeutralStyleWalksAtTheMidRadius() {
        let settings = CombatAISettings.vanilla.applyingRanges(to: .standard, tuning: nil)
        #expect(settings.walkRadius == 256)
        #expect(settings.weaponRangeHoldMult == 1.25)
    }

    @Test func anAggressiveStyleRunsInCloser() {
        var tuning = CombatStyleTuning.neutral
        tuning.offensiveMultiplier = 1
        tuning.defensiveMultiplier = 0
        let offensive = CombatAISettings.vanilla.applyingRanges(to: .standard, tuning: tuning)
        #expect(offensive.walkRadius == 128)
        #expect(offensive.slowdownDistance == 96)
        tuning.offensiveMultiplier = 0
        tuning.defensiveMultiplier = 1
        let defensive = CombatAISettings.vanilla.applyingRanges(to: .standard, tuning: tuning)
        #expect(defensive.walkRadius == 512)
    }

    @Test func theFlightTimesFollowTheStyle() {
        var style = CombatStyleTuning.FlightStyle()
        let base = CombatAISettings.vanilla.flight(style: style)
        #expect(base.groundSeconds == 12.5)
        #expect(base.groundSecondsMin == 8)
        #expect(base.groundChance == 0.5)
        #expect(base.airSeconds == 5.5)
        #expect(base.perchSeconds == 4)
        style.hoverTime = 1
        style.groundAttackTime = 0
        style.perchAttackTime = 0
        let tuned = CombatAISettings.vanilla.flight(style: style)
        #expect(tuned.airSeconds == 11)
        #expect(tuned.groundSeconds == 8)
        #expect(tuned.perchSeconds == 4)
    }

    @Test func theCycleGoesFromTheAirToAPerchOrTheGroundAndBack() {
        var cycle = CombatFlightCycle()
        var flight = CombatFlightSettings()
        flight.airSeconds = 1
        flight.perchSeconds = 1
        #expect(!cycle.advance(seconds: 0.5, settings: flight) { 0 })
        #expect(cycle.advance(seconds: 0.5, settings: flight) { 0 })
        #expect(cycle.stage == .perch)
        #expect(cycle.advance(seconds: 1, settings: flight) { 0 })
        #expect(cycle.stage == .air)
        #expect(cycle.advance(seconds: 1, settings: flight) { 0.9 })
        #expect(cycle.stage == .ground)
        // The ground attack lasts 8 + (12.5 - 8) × 0.9 = 12.05 s.
        #expect(!cycle.advance(seconds: 12, settings: flight) { 0 })
        #expect(cycle.advance(seconds: 0.1, settings: flight) { 0 })
        #expect(cycle.stage == .air)
        flight.groundChance = 0.5
        #expect(cycle.advance(seconds: 1, settings: flight) { 0.9 })
        #expect(cycle.stage == .air, "no perch and no ground attack: another air stage")
    }

    @Test func theReadoutNamesTheGameSettingsOrSaysTheyAreOff() {
        let readout = CombatStyleReadout(tuning: nil, base: .standard)
        #expect(readout.gameSettingsText(.vanilla, isOn: false)
            == "Game combat settings: off (OpenSky's numbers)")
        let text = readout.gameSettingsText(.vanilla, isOn: true)
        #expect(text.hasPrefix("Advance: walk inside 256 u, arrive at 0 u"))
        #expect(text.contains("Flight: orbit 4000 u, air 5.5 s, perch 4.0 s (50%), ground 12.5 s"))
    }
}
