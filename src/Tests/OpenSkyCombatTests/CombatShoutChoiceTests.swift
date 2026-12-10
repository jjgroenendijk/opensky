// The combat AI lists a shout only while the voice recovery left is at most 5 s.

import OpenSkyCombat
import Testing

struct CombatShoutChoiceTests {
    @Test func sixSecondsOfRecoveryLeftListNoShout() {
        #expect(CombatShoutChoice.allowsShouts(recoveryLeft: 0))
        #expect(CombatShoutChoice.allowsShouts(recoveryLeft: 5))
        #expect(!CombatShoutChoice.allowsShouts(recoveryLeft: 6))
    }
}
