// The combat aim tolerance: the larger of the race's aim angle tolerance and
// `fCombatAngleTolerance` (docs/skyrim/formats/actors.md#other-race-fields-in-the-game).

@testable import OpenSkyCombat
import Testing

struct CombatAimToleranceTests {
    @Test func theTurnsOutsideAFightHaveTheirOwnErrors() {
        #expect(CombatTurn.warningStart.degrees(raceAngular: 45) == 5)
        #expect(CombatTurn.warning.degrees(raceAngular: 45) == 45)
        #expect(CombatTurn.warning.degrees(raceAngular: 0) == 0)
        #expect(CombatTurn.warning.degrees(raceAngular: nil) == 5)
        #expect(CombatTurn.warning.degrees(raceAngular: .nan) == 5)
        #expect(CombatTurn.aimedWeapon.degrees(raceAngular: 45) == 1)
    }

    @Test func theRaceToleranceCountsOnlyAboveOneDegree() {
        #expect(CombatAimTolerance.degrees(raceAimAngle: 5) == 5)
        #expect(CombatAimTolerance.degrees(raceAimAngle: 0.5) == 1)
        #expect(CombatAimTolerance.degrees(raceAimAngle: nil) == 1)
        #expect(CombatAimTolerance.degrees(raceAimAngle: .nan) == 1)
    }
}
