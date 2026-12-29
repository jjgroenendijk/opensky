// Confidence decides who breaks off and who fights; Assistance decides whom an actor helps.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPerceptionInterface
import Testing

@MainActor
struct CombatTemperamentTests {
    private typealias Fixture = CombatBehaviorFixture

    private func temperament(_ confidence: Float, strength: Float) -> CombatTemperament {
        CombatTemperament(confidence: confidence, strengthRatio: strength)
    }

    @Test func eachConfidenceBreaksOffBelowItsOwnStrength() {
        #expect(temperament(0, strength: 10).breaksOff)
        #expect(!temperament(4, strength: 0.01).breaksOff)
        #expect(temperament(1, strength: 0.3).breaksOff)
        #expect(!temperament(1, strength: 0.45).breaksOff)
        #expect(temperament(2, strength: 0.1).breaksOff)
        #expect(!temperament(2, strength: 0.2).breaksOff)
        #expect(temperament(3, strength: 0.03).breaksOff)
        #expect(!temperament(3, strength: 0.05).breaksOff)
    }

    @Test func aNudgedConfidenceBlendsTheTwoLevelsAroundIt() {
        let settings = CombatAISettings.vanilla
        let halfway = settings.breakOffStrength(confidence: 1.5)
        #expect(abs(halfway - (0.375 + 0.15) / 2) < 0.0001)
        #expect(settings.breakOffStrength(confidence: 5) == 0.0375)
        #expect(settings.confidenceModifierRange == -0.25 ... 1)
    }

    @Test func theFollowDistanceComesFromTheSettings() {
        #expect(CombatAISettings.vanilla.followDistance(leaderIsPlayer: true) == 423)
    }

    /// Confidence 0 alone breaks a fight off.
    @Test func aCowardFleesFromTheFightItStarts() {
        var machine = Fixture.machine()
        var inputs = Fixture.inputs()
        inputs.temperament = temperament(0, strength: 5)
        let first = machine.step(seconds: Fixture.step, inputs: inputs)
        #expect(first.startedFight)
        #expect(first.phase == .approaching)
        #expect(machine.step(seconds: Fixture.step, inputs: inputs).phase == .fleeing)
    }

    @Test func aFoolhardyActorFightsOnWhenNearlyDead() {
        var machine = Fixture.machine()
        Fixture.run(&machine, seconds: 1, inputs: Fixture.inputs())
        var hurt = Fixture.inputs(healthFraction: 0.05)
        hurt.temperament = temperament(4, strength: 0.05)
        let step = machine.step(seconds: Fixture.step, inputs: hurt)
        #expect(step.phase != .fleeing)
    }

    @Test func assistanceHelpsOnlyTheReactionsItNames() {
        #expect(!CombatAssistance(value: 0).helps(.ally))
        #expect(CombatAssistance(value: 1).helps(.ally))
        #expect(!CombatAssistance(value: 1).helps(.friend))
        #expect(CombatAssistance(value: 2).helps(.friend))
        #expect(!CombatAssistance(value: 2).helps(.neutral))
    }

    @Test func nobodyHelpsAFrenziedAlly() {
        #expect(CombatAssistance(value: 2).helps(.ally, allyAggression: 2))
        #expect(!CombatAssistance(value: 2).helps(.ally, allyAggression: 3))
    }
}
